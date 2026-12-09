import jwt
import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import text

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
                "INSERT INTO users (email, password_hash, is_synthetic) VALUES ('s@x.co', NULL, true)"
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
