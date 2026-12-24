"""POST /logout, DELETE /me (spec/features/auth-logout-session.md, auth-account-deletion.md). 실제 PostgreSQL."""

import asyncio

import pytest
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.user_deletion_outbox_repository import (
    SqlUserDeletionOutboxRepository,
)
from app.adapter.outbound.persistence.user_identity_repository import (
    SqlUserIdentityRepository,
)
from tests.adapter.inbound.test_auth_flow import (  # noqa: F401 - 픽스처
    client,
    login,
    refresh,
    signup,
)

ME = "/api/v1/auth/me"
LOGOUT = "/api/v1/auth/logout"
USER_TABLES = ("users", "refresh_token", "user_identity", "oauth_attempt")


def error(response) -> tuple[int, str]:
    return response.status_code, response.json()["result"]["errorCode"]


async def rows(engine, sql: str):
    async with engine.connect() as conn:
        return [tuple(r) for r in (await conn.execute(text(sql))).all()]


async def withdraw(client, user_id="1", **headers):  # noqa: F811
    return await client.delete(ME, headers={"X-User-Id": user_id, **headers})


async def login_token(client, email="user@example.com") -> str:  # noqa: F811
    return (await login(client, email)).json()["result"]["refreshToken"]


# ---- 로그아웃


async def test_logout_revokes_only_that_token(client):  # noqa: F811
    await signup(client)
    phone, tablet = await login_token(client), await login_token(client)

    response = await client.post(LOGOUT, json={"refreshToken": phone})

    assert response.status_code == 200
    assert response.json() == {"code": 200, "result": {"loggedOut": True}}
    assert error(await refresh(client, phone)) == (401, "AUTH_INVALID_REFRESH_TOKEN")
    assert (await refresh(client, tablet)).status_code == 200


async def test_logout_twice_or_with_unknown_token_is_200(client, engine):  # noqa: F811
    await signup(client)
    token = await login_token(client)
    await client.post(LOGOUT, json={"refreshToken": token})
    before = await rows(engine, "SELECT revoked_at FROM refresh_token")

    for value in (token, "unknown"):
        response = await client.post(LOGOUT, json={"refreshToken": value})
        assert response.status_code == 200

    assert await rows(engine, "SELECT revoked_at FROM refresh_token") == before


@pytest.mark.parametrize("body", [{}, {"refreshToken": None}, []])
async def test_logout_without_token_is_400(client, body):  # noqa: F811
    assert error(await client.post(LOGOUT, json=body)) == (400, "AUTH_INVALID_REQUEST")


# ---- 탈퇴


async def test_withdraw_deletes_every_row_and_leaves_one_outbox_row(client, engine):  # noqa: F811
    await signup(client)
    await signup(client, "other@example.com")
    await login_token(client)
    await login_token(client, "other@example.com")
    async with engine.begin() as conn:
        for user_id in (1, 2):
            await conn.execute(
                text(
                    "INSERT INTO user_identity (user_id, provider, provider_user_id) "
                    "VALUES (:id, 'kakao', CAST(CAST(:id AS bigint) AS text))"
                ),
                {"id": user_id},
            )
            await conn.execute(
                text(
                    "INSERT INTO oauth_attempt (state_hash, challenge, user_id, expires_at) "
                    "VALUES (CAST(CAST(:id AS bigint) AS text), 'c', :id, now() + interval '1 hour')"
                ),
                {"id": user_id},
            )

    response = await withdraw(client, **{"X-Request-Id": "r-1"})

    assert response.status_code == 200
    assert response.json() == {"code": 200, "result": {"id": 1, "deleted": True}}
    for table in USER_TABLES:
        column = "id" if table == "users" else "user_id"
        assert await rows(engine, f"SELECT {column} FROM {table}") == [(2,)], table
    assert await rows(
        engine, "SELECT user_id, request_id, published_at FROM user_deletion_outbox"
    ) == [(1, "r-1", None)]


async def test_after_withdraw_everything_is_401_and_email_can_sign_up_again(client):  # noqa: F811
    await signup(client)
    token = await login_token(client)
    await withdraw(client)

    assert error(await login(client)) == (401, "AUTH_INVALID_CREDENTIALS")
    assert error(await refresh(client, token)) == (401, "AUTH_INVALID_REFRESH_TOKEN")
    me = await client.get(ME, headers={"X-User-Id": "1"})
    assert error(me) == (401, "AUTH_AUTH_REQUIRED")
    assert error(await withdraw(client)) == (401, "AUTH_AUTH_REQUIRED")
    assert (await signup(client)).json()["result"]["id"] == 2


async def test_withdraw_without_user_id_deletes_nothing(client, engine):  # noqa: F811
    await signup(client)

    assert error(await client.delete(ME)) == (401, "AUTH_AUTH_REQUIRED")

    assert await rows(engine, "SELECT count(*) FROM users") == [(1,)]
    assert await rows(engine, "SELECT count(*) FROM user_deletion_outbox") == [(0,)]


async def test_outbox_failure_keeps_the_account(client, engine, monkeypatch):  # noqa: F811
    await signup(client)

    async def fail(self, event):
        raise RuntimeError("outbox down")

    monkeypatch.setattr(SqlUserDeletionOutboxRepository, "add", fail)
    client._transport.raise_app_exceptions = False

    assert (await withdraw(client)).status_code == 500

    assert await rows(engine, "SELECT id FROM users") == [(1,)]


async def test_concurrent_refresh_login_and_withdraw_never_500(client, engine):  # noqa: F811
    for round_ in range(1, 16):
        email = f"race{round_}@example.com"
        user_id = (await signup(client, email)).json()["result"]["id"]
        token = await login_token(client, email)

        refreshed, logged_in, deleted = await asyncio.gather(
            refresh(client, token),
            login(client, email),
            withdraw(client, str(user_id)),
        )

        assert deleted.status_code == 200
        assert refreshed.status_code in (200, 401)
        assert logged_in.status_code in (200, 401)
        assert await rows(engine, "SELECT count(*) FROM refresh_token") == [(0,)]


@pytest.mark.parametrize("held", ["refresh", "login"])
async def test_token_insert_after_user_row_is_gone_is_401(client, engine, held):  # noqa: F811
    """유저 삭제가 아직 커밋되지 않은 동안 토큰을 넣으면 FK 확인이 기다렸다가 위반이 된다."""
    await signup(client)
    token = await login_token(client)
    async with engine.connect() as conn:
        await conn.execute(text("SELECT 1 FROM users WHERE id = 1 FOR UPDATE"))
        task = asyncio.create_task(
            refresh(client, token) if held == "refresh" else login(client)
        )
        for _ in range(100):
            await asyncio.sleep(0.05)
            waiting = await rows(
                engine, "SELECT count(*) FROM pg_locks WHERE NOT granted"
            )
            if waiting != [(0,)]:
                break
        # refresh 가 토큰 행을 잠그고 있으므로 CASCADE 없이 유저 행만 지운다
        await conn.execute(text("SET LOCAL session_replication_role = replica"))
        await conn.execute(text("DELETE FROM users WHERE id = 1"))
        await conn.commit()

    expected = {
        "refresh": "AUTH_INVALID_REFRESH_TOKEN",
        "login": "AUTH_INVALID_CREDENTIALS",
    }
    assert error(await task) == (401, expected[held])


async def test_kakao_user_who_withdrew_gets_a_new_account(client, engine):  # noqa: F811
    async def kakao_login(nickname: str) -> int:
        async with AsyncSession(engine) as session:
            user_id = await SqlUserIdentityRepository(session).find_or_create_user(
                "kakao", "777", nickname
            )
            await session.commit()
            return user_id

    first = await kakao_login("카카오 1")
    assert (await withdraw(client, str(first))).status_code == 200

    assert await kakao_login("카카오 1") > first
