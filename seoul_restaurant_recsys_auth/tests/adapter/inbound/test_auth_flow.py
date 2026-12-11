import json

import jwt
import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError

from app.core.config import Settings
from app.main import create_app


@pytest.fixture
async def client(database_url, engine, jwt_keys):
    private_path, _ = jwt_keys
    app = create_app(
        Settings(database_url=database_url, jwt_private_key_path=private_path)
    )
    async with AsyncClient(
        transport=ASGITransport(app=app), base_url="http://test"
    ) as client:
        yield client
    await app.state.engine.dispose()


async def signup(client, email="user@example.com", password="password123"):
    return await client.post(
        "/api/v1/auth/signup", json={"email": email, "password": password}
    )


async def login(client, email="user@example.com", password="password123"):
    return await client.post(
        "/api/v1/auth/login", json={"email": email, "password": password}
    )


async def refresh(client, token):
    return await client.post("/api/v1/auth/refresh", json={"refreshToken": token})


async def test_signup_login_refresh_flow(client, engine, jwt_keys):
    _, public_pem = jwt_keys

    created = await signup(client, "User@Example.com")
    logged_in = await login(client)

    assert created.status_code == 201
    assert created.json() == {
        "code": 201,
        "result": {"id": 1, "email": "user@example.com"},
    }
    pair = logged_in.json()["result"]
    claims = jwt.decode(
        pair["accessToken"],
        public_pem,
        algorithms=["RS256"],
        issuer="tastile-auth",
        options={"verify_exp": False},
    )
    assert claims["sub"] == "1"
    assert claims["exp"] - claims["iat"] == 900
    assert pair["expiresIn"] == 900

    async with engine.connect() as conn:
        stored = (
            (await conn.execute(text("SELECT token_hash FROM refresh_token")))
            .scalars()
            .all()
        )
        password_hash = (
            await conn.execute(text("SELECT password_hash FROM users"))
        ).scalar_one()
    assert stored != [pair["refreshToken"]] and len(stored[0]) == 64
    assert password_hash.startswith("$argon2")

    refreshed = await refresh(client, pair["refreshToken"])
    assert refreshed.status_code == 200
    new_token = refreshed.json()["result"]["refreshToken"]
    assert new_token != pair["refreshToken"]

    reused = await refresh(client, pair["refreshToken"])
    assert (reused.status_code, reused.json()["code"]) == (401, 401)
    assert reused.json()["result"]["errorCode"] == "AUTH_INVALID_REFRESH_TOKEN"
    assert (await refresh(client, new_token)).status_code == 200


async def test_duplicate_signup_ignores_case(client):
    await signup(client, "user@example.com")

    response = await signup(client, "USER@example.com")

    assert (response.status_code, response.json()["code"]) == (409, 409)
    assert response.json()["result"]["errorCode"] == "AUTH_EMAIL_TAKEN"


async def test_login_failures_are_indistinguishable(client, engine):
    await signup(client)
    async with engine.begin() as conn:
        await conn.execute(
            text(
                "INSERT INTO users (email, password_hash, is_synthetic, nickname) "
                "VALUES ('s@x.co', NULL, true, '합성 1')"
            )
        )

    responses = [
        await login(client, password="wrong-password"),
        await login(client, email="nobody@example.com"),
        await login(client, email="s@x.co"),
    ]

    bodies = {
        (
            r.status_code,
            r.json()["code"],
            r.json()["result"]["errorCode"],
            r.json()["result"]["message"],
        )
        for r in responses
    }
    assert bodies == {
        (
            401,
            401,
            "AUTH_INVALID_CREDENTIALS",
            "이메일 또는 비밀번호가 올바르지 않습니다.",
        )
    }


async def test_health_ready_reports_database_status(client):
    assert (await client.get("/health/live")).status_code == 200
    assert (await client.get("/health/ready")).status_code == 200


# ---- 커밋 → 응답 순서 (2026-12-11: 가입 201 직후 4ms 뒤 온 로그인이 401 이었다)


async def call_and_watch(app, path, body, on_response_start):
    """ASGI 앱을 직접 불러 응답 시작 시점에 on_response_start 를 실행한다. (상태, 본문)을 돌려준다."""
    payload = json.dumps(body).encode()
    sent = {"body": b""}

    async def receive():
        return {"type": "http.request", "body": payload, "more_body": False}

    async def send(message):
        if message["type"] == "http.response.start":
            sent["status"] = message["status"]
            await on_response_start()
        elif message["type"] == "http.response.body":
            sent["body"] += message.get("body", b"")

    scope = {
        "type": "http",
        "asgi": {"version": "3.0"},
        "http_version": "1.1",
        "method": "POST",
        "scheme": "http",
        "path": path,
        "raw_path": path.encode(),
        "query_string": b"",
        "headers": [(b"host", b"test"), (b"content-type", b"application/json")],
        "client": ("127.0.0.1", 1),
        "server": ("test", 80),
        "root_path": "",
    }
    await app(scope, receive, send)
    return sent["status"], json.loads(sent["body"])


async def committed(engine, sql):
    async with engine.connect() as conn:
        return (await conn.execute(text(sql))).scalar_one()


async def test_signup_is_committed_before_the_response_is_sent(client, engine):
    seen = []

    async def check():
        seen.append(await committed(engine, "SELECT count(*) FROM users"))

    status, _ = await call_and_watch(
        client._transport.app,
        "/api/v1/auth/signup",
        {"email": "user@example.com", "password": "password123"},
        check,
    )

    assert (status, seen) == (201, [1])


async def test_login_is_committed_before_the_response_is_sent(client, engine):
    await signup(client)
    seen = []

    async def check():
        seen.append(await committed(engine, "SELECT count(*) FROM refresh_token"))

    status, _ = await call_and_watch(
        client._transport.app,
        "/api/v1/auth/login",
        {"email": "user@example.com", "password": "password123"},
        check,
    )

    assert (status, seen) == (200, [1])


async def test_refresh_is_committed_before_the_response_is_sent(client, engine):
    await signup(client)
    token = (await login(client)).json()["result"]["refreshToken"]
    seen = []

    async def check():
        seen.append(
            await committed(
                engine,
                "SELECT count(*) FILTER (WHERE revoked_at IS NULL) FROM refresh_token",
            )
        )
        seen.append(await committed(engine, "SELECT count(*) FROM refresh_token"))

    status, _ = await call_and_watch(
        client._transport.app, "/api/v1/auth/refresh", {"refreshToken": token}, check
    )

    assert (status, seen) == (200, [1, 2])


def fail_commits(client, error) -> AsyncClient:
    """세션 커밋이 error 로 실패하는 같은 앱의 클라이언트 (커밋 시점의 DB 오류를 흉내 낸다).

    500 응답을 보낸 뒤 Starlette 가 예외를 다시 던지므로 응답만 받도록 raise_app_exceptions=False 로 연다.
    """
    app = client._transport.app
    real_factory = app.state.session_factory

    def factory():
        session = real_factory()

        async def commit():
            raise error

        session.commit = commit
        return session

    app.state.session_factory = factory
    return AsyncClient(
        transport=ASGITransport(app=app, raise_app_exceptions=False),
        base_url="http://test",
    )


@pytest.mark.parametrize(
    "error",
    [
        RuntimeError("commit failed"),
        IntegrityError("INSERT", {}, Exception("duplicate key value")),
    ],
    ids=["db-error", "unique-violation"],
)
async def test_failed_signup_commit_is_not_reported_as_success(client, engine, error):
    async with fail_commits(client, error) as failing:
        response = await signup(failing)

    assert (response.status_code, response.json()["code"]) == (500, 500)
    assert response.json()["result"]["errorCode"] == "AUTH_INTERNAL_ERROR"
    assert "duplicate" not in response.text and "commit" not in response.text
    assert await committed(engine, "SELECT count(*) FROM users") == 0


async def test_failed_login_and_refresh_commits_are_not_reported_as_success(
    client, engine
):
    await signup(client)
    token = (await login(client)).json()["result"]["refreshToken"]
    async with fail_commits(client, RuntimeError("commit failed")) as failing:
        responses = [await login(failing), await refresh(failing, token)]

    assert [(r.status_code, r.json()["result"]["errorCode"]) for r in responses] == [
        (500, "AUTH_INTERNAL_ERROR"),
        (500, "AUTH_INTERNAL_ERROR"),
    ]
    assert await committed(engine, "SELECT count(*) FROM refresh_token") == 1
