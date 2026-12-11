import asyncio
from urllib.parse import parse_qs, urlsplit

import httpx
import pytest

from app.adapter.outbound.kakao.http_kakao_client import HttpKakaoClient
from app.application.errors import KakaoLoginFailedError
from app.core.config import Settings
from tests.fake_kakao import ACCESS_TOKEN, FakeKakao

REDIRECT = "http://localhost:9000/api/v1/auth/kakao/callback"


def settings(**overrides) -> Settings:
    values = {
        "kakao_rest_api_key": "rest-key",
        "kakao_client_secret": "client-secret",
        "kakao_redirect_uri": REDIRECT,
        "kakao_auth_base_url": "http://kauth.fake",
        "kakao_api_base_url": "http://kapi.fake",
    }
    values.update(overrides)
    return Settings(**values)


@pytest.fixture
def fake():
    return FakeKakao()


def client_for(fake: FakeKakao, **overrides) -> HttpKakaoClient:
    return HttpKakaoClient(
        settings(**overrides), transport=httpx.ASGITransport(app=fake.app)
    )


@pytest.mark.parametrize(
    "key, secret, configured",
    [
        ("rest-key", "client-secret", True),
        ("", "client-secret", False),
        ("rest-key", "", False),
        ("  ", "client-secret", False),
    ],
)
def test_configured_only_with_both_non_blank_keys(key, secret, configured):
    client = HttpKakaoClient(
        settings(kakao_rest_api_key=key, kakao_client_secret=secret)
    )
    assert client.configured is configured


def test_settings_default_has_no_keys_and_local_redirect(monkeypatch):
    for name in ("AUTH_KAKAO_REST_API_KEY", "AUTH_KAKAO_CLIENT_SECRET"):
        monkeypatch.setenv(name, "")  # compose 의 ${X:-} 는 빈 문자열을 넘긴다

    current = Settings()

    assert HttpKakaoClient(current).configured is False
    assert current.kakao_redirect_uri == REDIRECT
    assert current.kakao_auth_base_url == "https://kauth.kakao.com"
    assert current.kakao_api_base_url == "https://kapi.kakao.com"
    assert current.kakao_timeout_seconds == 5.0


def test_authorize_url_has_client_id_redirect_code_and_state_but_no_scope_or_secret():
    url = HttpKakaoClient(settings()).authorize_url("state-1")

    parts = urlsplit(url)
    assert f"{parts.scheme}://{parts.netloc}{parts.path}" == (
        "http://kauth.fake/oauth/authorize"
    )
    assert parse_qs(parts.query) == {
        "client_id": ["rest-key"],
        "redirect_uri": [REDIRECT],
        "response_type": ["code"],
        "state": ["state-1"],
    }


async def test_fetch_member_id_exchanges_code_with_secret_then_reads_only_id(fake):
    member_id = await client_for(fake).fetch_member_id("kakao-code")

    assert member_id == 4242
    assert fake.token_requests == [
        {
            "grant_type": "authorization_code",
            "client_id": "rest-key",
            "redirect_uri": REDIRECT,
            "code": "kakao-code",
            "client_secret": "client-secret",
        }
    ]
    assert fake.me_requests == [f"Bearer {ACCESS_TOKEN}"]


async def test_member_without_any_consent_items_still_succeeds(fake):
    fake.me_response = (200, {"id": 5})

    assert await client_for(fake).fetch_member_id("kakao-code") == 5


@pytest.mark.parametrize(
    "token_response, me_response",
    [
        ((400, {"error": "invalid_grant"}), None),
        ((500, {"error": "server"}), None),
        ((200, {"token_type": "bearer"}), None),  # access_token 없음
        ((200, {"access_token": 3}), None),
        ((200, ["not", "object"]), None),
        (None, (401, {"code": -401})),
        (None, (200, {"id": "4242"})),
        (None, (200, {})),
        (None, (200, "plain")),
    ],
)
async def test_kakao_errors_and_strange_responses_fail(
    fake, token_response, me_response
):
    if token_response:
        fake.token_response = token_response
    if me_response:
        fake.me_response = me_response

    with pytest.raises(KakaoLoginFailedError) as error:
        await client_for(fake).fetch_member_id("kakao-code-raw")

    message = str(error.value)
    for secret in ("kakao-code-raw", "client-secret", ACCESS_TOKEN):
        assert secret not in message


@pytest.mark.parametrize("which", ["token", "me"])
async def test_non_json_body_fails(fake, which):
    setattr(fake, f"{which}_response", (200, b"<html>not json</html>"))

    with pytest.raises(KakaoLoginFailedError):
        await client_for(fake).fetch_member_id("kakao-code")


async def test_timeout_fails_quickly():
    """응답하지 않는 진짜 TCP 서버: 설정한 타임아웃 안에 실패로 끝난다."""

    async def hang(reader, writer):
        await asyncio.sleep(10)

    server = await asyncio.start_server(hang, "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    client = HttpKakaoClient(
        settings(
            kakao_auth_base_url=f"http://127.0.0.1:{port}",
            kakao_timeout_seconds=0.3,
        )
    )
    try:
        started = asyncio.get_running_loop().time()
        with pytest.raises(KakaoLoginFailedError):
            await client.fetch_member_id("kakao-code")
        assert asyncio.get_running_loop().time() - started < 2
    finally:
        server.close()


async def test_connection_refused_fails():
    client = HttpKakaoClient(settings(kakao_auth_base_url="http://127.0.0.1:9"))

    with pytest.raises(KakaoLoginFailedError):
        await client.fetch_member_id("kakao-code")
