import asyncio

import httpx
import jwt
import pytest

from app.adapter.outbound.apple.http_apple_client import HttpAppleClient
from app.application.errors import AppleUnavailableError, InvalidAppleCodeError
from app.core.config import Settings
from app.domain.errors import InvalidAppleTokenError
from tests.fake_apple import (
    BUNDLE_ID,
    CLIENT_PUBLIC_KEY,
    ISSUER,
    KEY_ID,
    REFRESH_TOKEN,
    TEAM_ID,
    FakeApple,
    apple_settings,
    identity_token,
)


class Ticks:
    def __init__(self):
        self.now = 1000.0

    def __call__(self) -> float:
        return self.now


@pytest.fixture
def fake():
    return FakeApple()


@pytest.fixture
def ticks():
    return Ticks()


@pytest.fixture
def client(fake, ticks):
    return HttpAppleClient(
        apple_settings(),
        transport=httpx.ASGITransport(app=fake.app),
        monotonic=ticks,
    )


@pytest.mark.parametrize(
    "blank", ["apple_team_id", "apple_key_id", "apple_private_key"]
)
def test_configured_only_with_all_three_keys(blank):
    assert HttpAppleClient(apple_settings()).configured is True
    assert HttpAppleClient(apple_settings(**{blank: "  "})).configured is False


def test_settings_defaults(monkeypatch):
    for name in ("TEAM_ID", "KEY_ID", "PRIVATE_KEY"):
        monkeypatch.setenv(f"AUTH_APPLE_{name}", "")

    current = Settings()

    assert HttpAppleClient(current).configured is False
    assert current.apple_bundle_id == BUNDLE_ID
    assert current.apple_base_url == "https://appleid.apple.com"
    assert current.apple_timeout_seconds == 5.0


async def test_verify_returns_claims_of_signed_token(client):
    claims = await client.verify_identity_token(identity_token("sub-9"))

    assert claims["sub"] == "sub-9"


@pytest.mark.parametrize(
    "token",
    [
        identity_token(signer="second"),
        "not-a-jwt",
        jwt.encode({"sub": "x"}, "k" * 32, algorithm="HS256", headers={"kid": "first"}),
    ],
    ids=["other-key", "garbage", "hs256"],
)
async def test_bad_signature_is_invalid(client, token):
    with pytest.raises(InvalidAppleTokenError):
        await client.verify_identity_token(token)


async def test_keys_cached_for_an_hour(client, fake, ticks):
    await client.verify_identity_token(identity_token())
    ticks.now += 3599
    await client.verify_identity_token(identity_token())
    assert fake.key_requests == 1

    ticks.now += 1
    await client.verify_identity_token(identity_token())
    assert fake.key_requests == 2


async def test_unknown_kid_refetches_keys_once(client, fake):
    await client.verify_identity_token(identity_token())
    fake.published = ["first", "second"]

    claims = await client.verify_identity_token(identity_token(kid="second"))

    assert claims["sub"] == "apple-sub-1"
    assert fake.key_requests == 2


async def test_unknown_kid_after_refetch_is_invalid(client, fake):
    await client.verify_identity_token(identity_token())

    with pytest.raises(InvalidAppleTokenError):
        await client.verify_identity_token(identity_token(kid="second"))
    assert fake.key_requests == 2


async def test_key_server_timeout_is_unavailable():
    async def hang(reader, writer):
        await asyncio.sleep(10)

    server = await asyncio.start_server(hang, "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    try:
        client = HttpAppleClient(
            apple_settings(
                apple_base_url=f"http://127.0.0.1:{port}",
                apple_timeout_seconds=0.1,
            )
        )
        with pytest.raises(AppleUnavailableError):
            await client.verify_identity_token(identity_token())
    finally:
        server.close()


async def test_exchange_and_revoke_send_signed_client_secret(client, fake):
    refresh_token = await client.exchange_code("the-code")
    await client.revoke(refresh_token)

    assert refresh_token == REFRESH_TOKEN
    [exchange] = fake.token_requests
    assert (exchange["grant_type"], exchange["code"]) == (
        "authorization_code",
        "the-code",
    )
    [revoke] = fake.revoke_requests
    assert (revoke["token"], revoke["token_type_hint"]) == (
        REFRESH_TOKEN,
        "refresh_token",
    )
    for request in (exchange, revoke):
        assert request["client_id"] == BUNDLE_ID
        secret = request["client_secret"]
        assert jwt.get_unverified_header(secret)["kid"] == KEY_ID
        claims = jwt.decode(
            secret, CLIENT_PUBLIC_KEY, algorithms=["ES256"], audience=ISSUER
        )
        assert (claims["iss"], claims["sub"]) == (TEAM_ID, BUNDLE_ID)
        assert claims["exp"] - claims["iat"] == 300


async def test_invalid_grant_is_invalid_code(client, fake):
    fake.token_response = (400, {"error": "invalid_grant"})

    with pytest.raises(InvalidAppleCodeError):
        await client.exchange_code("used-code")


@pytest.mark.parametrize(
    "response",
    [
        (500, {"error": "boom"}),
        (503, b"<html>"),
        (400, {"error": "invalid_client"}),
        (200, b"<html>"),
        (200, {"access_token": "a"}),
    ],
    ids=["500", "503", "invalid-client", "not-json", "no-refresh-token"],
)
async def test_other_exchange_failures_are_unavailable(client, fake, response):
    fake.token_response = response

    with pytest.raises(AppleUnavailableError):
        await client.exchange_code("code")


async def test_revoke_failure_is_unavailable(client, fake):
    fake.revoke_response = (500, {"error": "boom"})

    with pytest.raises(AppleUnavailableError):
        await client.revoke("token")


async def test_broken_private_key_is_unavailable(fake):
    client = HttpAppleClient(
        apple_settings(apple_private_key="not-a-key"),
        transport=httpx.ASGITransport(app=fake.app),
    )

    with pytest.raises(AppleUnavailableError):
        await client.exchange_code("code")
    assert fake.calls == []


def _token_with_header(header: dict) -> str:
    import base64
    import json

    def part(value: dict) -> str:
        return (
            base64.urlsafe_b64encode(json.dumps(value).encode()).rstrip(b"=").decode()
        )

    return f"{part(header)}.{part({'sub': 'x'})}.c2ln"


@pytest.mark.parametrize("kid", [[], ["k"], {"a": 1}, 7, None])
async def test_malformed_kid_is_invalid_without_fetching_keys(client, fake, kid):
    header = {"alg": "RS256", "typ": "JWT"} | ({} if kid is None else {"kid": kid})

    with pytest.raises(InvalidAppleTokenError):
        await client.verify_identity_token(_token_with_header(header))
    assert fake.key_requests == 0
