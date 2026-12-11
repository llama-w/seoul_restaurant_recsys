"""카카오 로그인 종단 (spec/features/auth-kakao-login.md 인수 조건). 진짜 PostgreSQL + 가짜 카카오 서버."""

import asyncio
import json
import logging
from urllib.parse import parse_qs, urlsplit

import httpx
import jwt
import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import text

from app.adapter.outbound.kakao.http_kakao_client import HttpKakaoClient
from app.core.config import Settings
from app.core.logging import JsonFormatter
from app.domain.oauth import challenge_of
from app.main import create_app
from tests.fake_kakao import ACCESS_TOKEN, FakeKakao

VERIFIER = "tastile-flow-verifier-0123456789abcdefghijklmnop"
CHALLENGE = challenge_of(VERIFIER)
REST_KEY = "rest-key-raw-value"
CLIENT_SECRET = "client-secret-raw-value"
KAKAO_CODE = "kakao-authorization-code-raw"
START = "/api/v1/auth/kakao/start"
CALLBACK = "/api/v1/auth/kakao/callback"
TOKEN = "/api/v1/auth/kakao/token"


def kakao_settings(database_url, jwt_keys, **overrides) -> Settings:
    values = {
        "database_url": database_url,
        "jwt_private_key_path": jwt_keys[0],
        "kakao_rest_api_key": REST_KEY,
        "kakao_client_secret": CLIENT_SECRET,
        "kakao_auth_base_url": "http://kauth.fake",
        "kakao_api_base_url": "http://kapi.fake",
    }
    values.update(overrides)
    return Settings(**values)


@pytest.fixture
def fake():
    return FakeKakao()


@pytest.fixture
async def make_client(database_url, engine, jwt_keys, fake):
    apps = []

    async def make(**overrides) -> AsyncClient:
        settings = kakao_settings(database_url, jwt_keys, **overrides)
        app = create_app(settings)
        app.state.kakao_client = HttpKakaoClient(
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
    """auth 가 남긴 모든 로그(DEBUG 포함, 서비스 JSON 포맷)를 한 문자열로.

    테스트 쪽 httpx 클라이언트(http://test 로 보내는 요청)가 남기는 줄만 뺀다: auth 의 로그가 아니다.
    """
    caplog.set_level(logging.DEBUG)
    formatter = JsonFormatter("auth")

    def text_() -> str:
        return "\n".join(
            formatter.format(record)
            for record in caplog.records
            if not (record.name == "httpx" and " http://test/" in record.getMessage())
        )

    return text_


def query(url: str) -> dict[str, str]:
    return {k: v[0] for k, v in parse_qs(urlsplit(url).query).items()}


async def start(client) -> str:
    response = await client.get(START, params={"challenge": CHALLENGE})
    assert response.status_code == 302, response.text
    return query(response.headers["location"])["state"]


async def callback(client, **params) -> httpx.Response:
    return await client.get(CALLBACK, params=params)


async def login_code(client) -> str:
    state = await start(client)
    response = await callback(client, code=KAKAO_CODE, state=state)
    assert response.status_code == 302, response.text
    return query(response.headers["location"])["code"]


async def exchange(client, code, verifier=VERIFIER) -> httpx.Response:
    return await client.post(TOKEN, json={"code": code, "verifier": verifier})


async def rows(engine, sql: str) -> list[tuple]:
    async with engine.connect() as conn:
        return [tuple(r) for r in (await conn.execute(text(sql))).all()]


def error_of(response: httpx.Response) -> tuple[int, int, str]:
    body = response.json()
    return response.status_code, body["code"], body["result"]["errorCode"]


# ---- 성공


async def test_first_login_creates_user_and_identity_and_token_sub_is_user(
    client, engine, jwt_keys, fake
):
    response = await client.get(START, params={"challenge": CHALLENGE})
    location = response.headers["location"]
    assert location.startswith("http://kauth.fake/oauth/authorize?")
    assert "scope" not in query(location)
    state = query(location)["state"]

    called_back = await callback(client, code=KAKAO_CODE, state=state)
    assert called_back.status_code == 302
    app_url = called_back.headers["location"]
    assert app_url.startswith("tastile://auth/kakao?code=")

    token = await exchange(client, query(app_url)["code"])

    assert token.status_code == 200
    pair = token.json()["result"]
    assert set(pair) == {"accessToken", "refreshToken", "tokenType", "expiresIn"}
    [(user_id,)] = await rows(engine, "SELECT id FROM users")
    assert await rows(
        engine, "SELECT user_id, provider, provider_user_id FROM user_identity"
    ) == [(user_id, "kakao", "4242")]
    claims = jwt.decode(
        pair["accessToken"], jwt_keys[1], algorithms=["RS256"], issuer="tastile-auth"
    )
    assert claims["sub"] == str(user_id)
    assert fake.token_requests[0]["code"] == KAKAO_CODE
    assert await rows(engine, "SELECT * FROM oauth_attempt") == []  # 교환 뒤 지운다


async def test_relogin_returns_same_user_without_new_rows(client, engine, jwt_keys):
    subs = []
    for _ in range(2):
        pair = (await exchange(client, await login_code(client))).json()["result"]
        subs.append(
            jwt.decode(
                pair["accessToken"],
                jwt_keys[1],
                algorithms=["RS256"],
                issuer="tastile-auth",
            )["sub"]
        )

    assert subs[0] == subs[1]
    assert await rows(engine, "SELECT count(*) FROM users") == [(1,)]
    assert await rows(engine, "SELECT count(*) FROM user_identity") == [(1,)]


async def test_concurrent_logins_of_same_member_make_one_user(client, engine):
    states = [await start(client) for _ in range(4)]

    responses = await asyncio.gather(
        *(callback(client, code=KAKAO_CODE, state=s) for s in states)
    )

    assert all(
        r.headers["location"].startswith("tastile://auth/kakao?code=")
        for r in responses
    )
    assert await rows(engine, "SELECT count(*) FROM users") == [(1,)]
    assert await rows(engine, "SELECT count(*) FROM user_identity") == [(1,)]


async def test_login_code_is_committed_before_the_redirect_is_sent(make_client, engine):
    """앱은 302 를 받자마자 token 을 부른다: 응답을 보내기 전에 loginCode 가 커밋돼 있어야 한다."""
    async with await make_client() as client:
        state = await start(client)
        app = client._transport.app
    seen_at_response_start = []

    async def receive():
        return {"type": "http.request", "body": b"", "more_body": False}

    async def send(message):
        if message["type"] == "http.response.start":
            seen_at_response_start.extend(
                await rows(
                    engine,
                    "SELECT count(*) FROM oauth_attempt WHERE login_code_hash IS NOT NULL",
                )
            )

    scope = {
        "type": "http",
        "asgi": {"version": "3.0"},
        "http_version": "1.1",
        "method": "GET",
        "scheme": "http",
        "path": CALLBACK,
        "raw_path": CALLBACK.encode(),
        "query_string": f"code={KAKAO_CODE}&state={state}".encode(),
        "headers": [(b"host", b"test")],
        "client": ("127.0.0.1", 1),
        "server": ("test", 80),
        "root_path": "",
    }
    await app(scope, receive, send)

    assert seen_at_response_start == [(1,)]


# ---- 개인정보·비밀값


async def test_nickname_and_email_are_not_stored_logged_or_returned(
    client, engine, logs
):
    state = await start(client)
    called_back = await callback(client, code=KAKAO_CODE, state=state)
    token = await exchange(client, query(called_back.headers["location"])["code"])

    dump = json.dumps(
        await rows(engine, "SELECT * FROM users")
        + await rows(engine, "SELECT * FROM user_identity")
        + await rows(engine, "SELECT * FROM oauth_attempt"),
        default=str,
        ensure_ascii=False,
    )
    everything = dump + logs() + called_back.headers["location"] + token.text
    for private in ("닉네임비밀", "secret.person@kakao.test"):
        assert private not in everything


async def test_member_without_consent_items_logs_in(client, fake):
    fake.me_response = (200, {"id": 31337})

    assert (await exchange(client, await login_code(client))).status_code == 200


async def test_no_secret_or_one_time_value_in_any_log(client, fake, logs):
    state = await start(client)
    called_back = await callback(client, code=KAKAO_CODE, state=state)
    code = query(called_back.headers["location"])["code"]
    token = await exchange(client, code)
    await exchange(client, code)  # 재사용 401
    await callback(client, code=KAKAO_CODE, state=state)  # 재사용 400
    await client.get(START, params={"challenge": "bad"})  # 400
    fake.token_response = (500, {"error": "boom"})
    await callback(client, code=KAKAO_CODE, state=await start(client))  # FAILED

    text_ = logs()
    assert "request completed" in text_
    pair = token.json()["result"]
    for secret in (
        CLIENT_SECRET,
        KAKAO_CODE,
        ACCESS_TOKEN,
        state,
        code,
        VERIFIER,
        CHALLENGE,
        pair["accessToken"],
        pair["refreshToken"],
    ):
        assert secret not in text_, secret
    assert "kakao login failed" in text_  # 실패는 이유만 남긴다


# ---- state


@pytest.mark.parametrize("case", ["missing", "unknown", "expired", "reused"])
async def test_invalid_state_is_400_without_calling_kakao(client, engine, fake, case):
    state = await start(client)
    if case == "missing":
        params = {"code": KAKAO_CODE}
    elif case == "unknown":
        params = {"code": KAKAO_CODE, "state": "never-issued"}
    elif case == "expired":
        async with engine.begin() as conn:
            await conn.execute(
                text(
                    "UPDATE oauth_attempt SET expires_at = now() - interval '1 second'"
                )
            )
        params = {"code": KAKAO_CODE, "state": state}
    else:
        await callback(client, code=KAKAO_CODE, state=state)
        fake.token_requests.clear()
        params = {"code": KAKAO_CODE, "state": state}

    response = await callback(client, **params)

    assert error_of(response) == (400, 400, "AUTH_KAKAO_INVALID_STATE")
    assert fake.token_requests == []


async def test_same_state_twice_at_once_calls_kakao_once(client, engine, fake):
    state = await start(client)

    responses = await asyncio.gather(
        callback(client, code=KAKAO_CODE, state=state),
        callback(client, code=KAKAO_CODE, state=state),
    )

    assert sorted(r.status_code for r in responses) == [302, 400]
    assert len(fake.token_requests) == 1


async def test_access_denied_goes_back_to_app_as_cancelled(client, fake):
    state = await start(client)

    response = await callback(
        client,
        error="access_denied",
        error_description="User denied access",
        state=state,
    )

    assert response.status_code == 302
    assert (
        response.headers["location"]
        == "tastile://auth/kakao?error=AUTH_KAKAO_CANCELLED"
    )
    assert fake.token_requests == []


@pytest.mark.parametrize(
    "token_response, me_response",
    [
        ((400, {"error": "invalid_grant"}), None),
        (None, (200, {"id": "not-a-number"})),
        (None, (200, b"<html>")),
    ],
)
async def test_kakao_failure_goes_back_as_failed_and_creates_no_user(
    client, engine, fake, token_response, me_response
):
    if token_response:
        fake.token_response = token_response
    if me_response:
        fake.me_response = me_response
    state = await start(client)

    response = await callback(client, code=KAKAO_CODE, state=state)

    assert (
        response.headers["location"] == "tastile://auth/kakao?error=AUTH_KAKAO_FAILED"
    )
    assert await rows(engine, "SELECT count(*) FROM users") == [(0,)]


async def test_kakao_timeout_goes_back_as_failed(make_client, engine):
    async def hang(reader, writer):
        await asyncio.sleep(10)

    server = await asyncio.start_server(hang, "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    try:
        async with await make_client() as client:
            client._transport.app.state.kakao_client = HttpKakaoClient(
                Settings(
                    kakao_rest_api_key=REST_KEY,
                    kakao_client_secret=CLIENT_SECRET,
                    kakao_auth_base_url=f"http://127.0.0.1:{port}",
                    kakao_timeout_seconds=0.3,
                )
            )
            response = await callback(
                client, code=KAKAO_CODE, state=await start(client)
            )
    finally:
        server.close()

    assert (
        response.headers["location"] == "tastile://auth/kakao?error=AUTH_KAKAO_FAILED"
    )
    assert await rows(engine, "SELECT count(*) FROM users") == [(0,)]


# ---- loginCode


async def test_bad_login_codes_all_get_the_same_401(client, engine):
    used = await login_code(client)
    assert (await exchange(client, used)).status_code == 200
    expired = await login_code(client)
    async with engine.begin() as conn:
        await conn.execute(
            text("UPDATE oauth_attempt SET expires_at = now() - interval '1 second'")
        )
    mismatched = await login_code(client)
    state_only = await start(client)

    responses = [
        await exchange(client, "wrong-code"),
        await exchange(client, used),  # 재사용
        await exchange(client, expired),  # 60초 경과
        await exchange(client, mismatched, verifier="x" * 43),  # verifier 불일치
        await exchange(client, state_only),  # state 는 loginCode 가 아니다
    ]

    assert {(r.status_code, r.text) for r in responses} == {
        (
            401,
            json.dumps(
                {
                    "code": 401,
                    "result": {
                        "errorCode": "AUTH_KAKAO_INVALID_CODE",
                        "message": "로그인 코드가 유효하지 않습니다.",
                    },
                },
                ensure_ascii=False,
                separators=(",", ":"),
            ),
        )
    }


async def test_same_login_code_twice_at_once_issues_tokens_once(client):
    code = await login_code(client)

    responses = await asyncio.gather(exchange(client, code), exchange(client, code))

    assert sorted(r.status_code for r in responses) == [200, 401]


async def test_token_request_without_fields_is_invalid_request(client):
    response = await client.post(TOKEN, json={"code": "x"})

    assert error_of(response) == (400, 400, "AUTH_INVALID_REQUEST")


# ---- start


@pytest.mark.parametrize(
    "params", [{}, {"challenge": "short"}, {"challenge": CHALLENGE + "x"}]
)
async def test_start_rejects_bad_challenge(client, params):
    response = await client.get(START, params=params)

    assert error_of(response) == (400, 400, "AUTH_INVALID_REQUEST")


@pytest.mark.parametrize("key, secret", [("", ""), ("", CLIENT_SECRET), (REST_KEY, "")])
async def test_without_keys_only_start_is_503(make_client, key, secret):
    async with await make_client() as client:
        client._transport.app.state.kakao_client = HttpKakaoClient(
            Settings(kakao_rest_api_key=key, kakao_client_secret=secret)
        )
        ready = await client.get("/health/ready")
        signed_up = await client.post(
            "/api/v1/auth/signup", json={"email": "a@b.co", "password": "password123"}
        )
        logged_in = await client.post(
            "/api/v1/auth/login", json={"email": "a@b.co", "password": "password123"}
        )
        started = await client.get(START, params={"challenge": CHALLENGE})

    assert ready.status_code == 200
    assert (signed_up.status_code, logged_in.status_code) == (201, 200)
    assert error_of(started) == (503, 503, "AUTH_KAKAO_NOT_CONFIGURED")


def test_app_built_from_blank_env_keys_is_not_configured(monkeypatch):
    monkeypatch.setenv("AUTH_KAKAO_REST_API_KEY", "")
    monkeypatch.setenv("AUTH_KAKAO_CLIENT_SECRET", "")

    app = create_app()

    assert app.state.kakao_client.configured is False


# ---- 이메일 로그인과 함께


async def test_kakao_user_cannot_email_login_and_can_refresh(client, engine):
    pair = (await exchange(client, await login_code(client))).json()["result"]

    for email in ("", "kakao@kakao.test", "4242@kakao"):
        response = await client.post(
            "/api/v1/auth/login", json={"email": email, "password": "password123"}
        )
        assert error_of(response) == (401, 401, "AUTH_INVALID_CREDENTIALS")
    refreshed = await client.post(
        "/api/v1/auth/refresh", json={"refreshToken": pair["refreshToken"]}
    )
    assert refreshed.status_code == 200


async def test_email_and_kakao_users_are_separate(client, engine):
    signed_up = await client.post(
        "/api/v1/auth/signup", json={"email": "a@b.co", "password": "password123"}
    )
    await exchange(client, await login_code(client))

    assert signed_up.status_code == 201
    assert await rows(engine, "SELECT email FROM users ORDER BY id") == [
        ("a@b.co",),
        (None,),
    ]
