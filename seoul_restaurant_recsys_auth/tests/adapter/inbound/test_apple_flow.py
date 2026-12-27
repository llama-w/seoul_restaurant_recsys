"""Apple 로그인 종단 (spec/features/auth-apple-login.md 인수 조건). 진짜 PostgreSQL + 가짜 Apple 서버."""

import asyncio
import json
import logging

import httpx
import jwt
import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import text

from app.adapter.outbound.apple.http_apple_client import HttpAppleClient
from app.core.logging import JsonFormatter
from app.main import create_app
from tests.fake_apple import (
    NONCE,
    PRIVATE_KEY,
    REFRESH_TOKEN,
    FakeApple,
    apple_settings,
    identity_token,
)

TOKEN = "/api/v1/auth/apple/token"
ME = "/api/v1/auth/me"
CODE = "apple-authorization-code-raw"


@pytest.fixture
def fake():
    return FakeApple()


@pytest.fixture
async def make_client(database_url, engine, jwt_keys, fake):
    apps = []

    async def make(**overrides) -> AsyncClient:
        settings = apple_settings(
            database_url=database_url,
            jwt_private_key_path=jwt_keys[0],
            **overrides,
        )
        app = create_app(settings)
        app.state.apple_client = HttpAppleClient(
            settings, transport=ASGITransport(app=fake.app)
        )
        apps.append(app)
        return AsyncClient(transport=ASGITransport(app=app), base_url="http://test")

    yield make
    for app in apps:
        await app.state.engine.dispose()


@pytest.fixture
async def client(make_client):
    async with await make_client() as client:
        yield client


@pytest.fixture
def logs(caplog):
    """auth 가 남긴 모든 로그를 서비스 JSON 포맷의 한 문자열로."""
    caplog.set_level(logging.DEBUG)
    formatter = JsonFormatter("auth")

    def text_() -> str:
        return "\n".join(
            formatter.format(record)
            for record in caplog.records
            if not (record.name == "httpx" and " http://test/" in record.getMessage())
        )

    return text_


async def apple_login(client, token: str | None = None) -> httpx.Response:
    body = {"identityToken": token or identity_token(), "nonce": NONCE}
    return await client.post(TOKEN, json=body)


async def rows(engine, sql: str) -> list[tuple]:
    async with engine.connect() as conn:
        return [tuple(r) for r in (await conn.execute(text(sql))).all()]


def error_of(response: httpx.Response) -> tuple[int, int, str]:
    body = response.json()
    return response.status_code, body["code"], body["result"]["errorCode"]


def sub_of(response: httpx.Response, jwt_keys) -> str:
    access = response.json()["result"]["accessToken"]
    return jwt.decode(access, jwt_keys[1], algorithms=["RS256"])["sub"]


async def test_first_login_creates_user_and_identity(client, engine, jwt_keys):
    response = await apple_login(client)

    assert response.status_code == 200
    assert set(response.json()["result"]) == {
        "accessToken",
        "refreshToken",
        "tokenType",
        "expiresIn",
    }
    [(user_id,)] = await rows(engine, "SELECT id FROM users")
    assert await rows(
        engine, "SELECT user_id, provider, provider_user_id FROM user_identity"
    ) == [(user_id, "apple", "apple-sub-1")]
    assert sub_of(response, jwt_keys) == str(user_id)


async def test_relogin_returns_same_user_without_new_rows(client, engine, jwt_keys):
    first, second = await apple_login(client), await apple_login(client)

    assert sub_of(first, jwt_keys) == sub_of(second, jwt_keys)
    assert await rows(engine, "SELECT count(*) FROM users") == [(1,)]
    assert await rows(engine, "SELECT count(*) FROM user_identity") == [(1,)]


async def test_concurrent_first_login_creates_one_user(client, engine):
    responses = await asyncio.gather(*(apple_login(client) for _ in range(4)))

    assert [r.status_code for r in responses] == [200] * 4
    assert await rows(engine, "SELECT count(*) FROM users") == [(1,)]
    assert await rows(engine, "SELECT count(*) FROM user_identity") == [(1,)]


@pytest.mark.parametrize(
    "token",
    [
        identity_token(signer="second"),
        identity_token(iss="https://evil.test"),
        identity_token(aud="com.other.app"),
        identity_token(exp=1),
        identity_token(nonce="0" * 64),
    ],
    ids=["signature", "iss", "aud", "expired", "nonce"],
)
async def test_bad_token_is_401_and_creates_no_user(client, engine, token):
    response = await apple_login(client, token)

    assert error_of(response) == (401, 401, "AUTH_APPLE_INVALID_TOKEN")
    assert await rows(engine, "SELECT count(*) FROM users") == [(0,)]


@pytest.mark.parametrize(
    "content",
    [b"", b"{", b"[]", b"{}", b'{"identityToken": 1, "nonce": "n"}'],
)
async def test_malformed_body_is_401_not_422(client, content):
    response = await client.post(
        TOKEN, content=content, headers={"Content-Type": "application/json"}
    )

    assert error_of(response) == (401, 401, "AUTH_APPLE_INVALID_TOKEN")


async def test_key_server_failure_is_503(make_client, engine):
    async with await make_client() as client:

        async def down(request):
            raise httpx.ConnectTimeout("timeout")

        client._transport.app.state.apple_client = HttpAppleClient(
            apple_settings(), transport=httpx.MockTransport(down)
        )
        response = await apple_login(client)

    assert error_of(response) == (503, 503, "AUTH_APPLE_UNAVAILABLE")
    assert await rows(engine, "SELECT count(*) FROM users") == [(0,)]


async def test_without_keys_only_apple_login_is_503(make_client):
    async with await make_client(apple_private_key="") as client:
        ready = await client.get("/health/ready")
        signed_up = await client.post(
            "/api/v1/auth/signup", json={"email": "a@b.co", "password": "password123"}
        )
        logged_in = await client.post(
            "/api/v1/auth/login", json={"email": "a@b.co", "password": "password123"}
        )
        apple = await apple_login(client)

    assert ready.status_code == 200
    assert (signed_up.status_code, logged_in.status_code) == (201, 200)
    assert error_of(apple) == (503, 503, "AUTH_APPLE_UNAVAILABLE")


async def test_email_and_name_claims_are_not_stored_logged_or_returned(
    client, engine, logs
):
    token = identity_token(email="secret.person@apple.test", name="비밀이름")

    response = await apple_login(client, token)

    assert response.status_code == 200
    dump = json.dumps(
        await rows(engine, "SELECT * FROM users")
        + await rows(engine, "SELECT * FROM user_identity"),
        default=str,
        ensure_ascii=False,
    )
    everything = dump + logs() + response.text
    for private in ("secret.person@apple.test", "비밀이름"):
        assert private not in everything


async def test_identity_token_is_in_no_log_or_error_response(client, logs):
    good = identity_token()
    bad = identity_token(aud="com.other.app")

    await apple_login(client, good)
    rejected = await apple_login(client, bad)

    text_ = logs()
    assert "request completed" in text_
    for secret in (good, bad, NONCE):
        assert secret not in text_
        assert secret not in rejected.text


async def apple_user(client, engine) -> str:
    assert (await apple_login(client)).status_code == 200
    [(user_id,)] = await rows(engine, "SELECT id FROM users")
    return str(user_id)


async def withdraw(client, user_id: str, body: dict | None = None) -> httpx.Response:
    headers = {"X-User-Id": user_id}
    if body is None:
        return await client.delete(ME, headers=headers)
    return await client.request("DELETE", ME, headers=headers, json=body)


async def counts(engine) -> tuple[int, int]:
    [row] = await rows(
        engine,
        "SELECT (SELECT count(*) FROM users), "
        "(SELECT count(*) FROM user_deletion_outbox)",
    )
    return row


@pytest.mark.parametrize("body", [None, {}, {"appleAuthorizationCode": None}])
async def test_apple_user_without_code_is_400_and_kept(client, engine, fake, body):
    user_id = await apple_user(client, engine)

    response = await withdraw(client, user_id, body)

    assert error_of(response) == (400, 400, "AUTH_APPLE_REAUTH_REQUIRED")
    assert await counts(engine) == (1, 0)
    assert fake.calls == []


async def test_apple_user_with_code_is_revoked_and_deleted(client, engine, fake):
    user_id = await apple_user(client, engine)

    response = await withdraw(client, user_id, {"appleAuthorizationCode": CODE})

    assert response.json() == {
        "code": 200,
        "result": {"id": int(user_id), "deleted": True},
    }
    assert fake.calls == ["exchange", "revoke"]
    assert fake.token_requests[0]["code"] == CODE
    assert fake.revoke_requests[0]["token"] == REFRESH_TOKEN
    assert await counts(engine) == (0, 1)


async def test_invalid_grant_is_400_and_keeps_user(client, engine, fake):
    user_id = await apple_user(client, engine)
    fake.token_response = (400, {"error": "invalid_grant"})

    response = await withdraw(client, user_id, {"appleAuthorizationCode": CODE})

    assert error_of(response) == (400, 400, "AUTH_APPLE_INVALID_CODE")
    assert await counts(engine) == (1, 0)


async def test_apple_5xx_still_deletes(client, engine, fake, logs):
    user_id = await apple_user(client, engine)
    fake.revoke_response = (500, {"error": "boom"})

    response = await withdraw(client, user_id, {"appleAuthorizationCode": CODE})

    assert response.status_code == 200
    assert await counts(engine) == (0, 1)
    assert "apple revoke skipped" in logs()


async def test_apple_user_is_deleted_without_keys(make_client, engine, fake):
    async with await make_client() as client:
        user_id = await apple_user(client, engine)
    async with await make_client(apple_private_key="") as client:
        response = await withdraw(client, user_id, {"appleAuthorizationCode": CODE})

    assert response.status_code == 200
    assert fake.calls == []
    assert await counts(engine) == (0, 1)


async def test_withdraw_leaks_no_secret(client, engine, fake, logs):
    user_id = await apple_user(client, engine)
    body = {"appleAuthorizationCode": CODE}
    fake.token_response = (400, {"error": "invalid_grant"})
    rejected = await withdraw(client, user_id, body)
    fake.token_response = (200, {"refresh_token": REFRESH_TOKEN})
    deleted = await withdraw(client, user_id, body)

    everything = logs() + rejected.text + deleted.text
    client_secret = fake.token_requests[0]["client_secret"]
    for secret in (CODE, REFRESH_TOKEN, client_secret, PRIVATE_KEY.splitlines()[1]):
        assert secret not in everything
