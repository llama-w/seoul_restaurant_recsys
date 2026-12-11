import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.refresh_token_repository import (
    SqlRefreshTokenRepository,
)
from app.adapter.outbound.persistence.user_repository import SqlUserRepository
from app.application.errors import EmailTakenError, NicknameTakenError


@pytest.fixture
async def session(engine):
    async with AsyncSession(engine, expire_on_commit=False) as session:
        yield session
        await session.rollback()


async def test_migration_creates_expected_tables(engine):
    async with engine.connect() as conn:
        rows = await conn.execute(
            text(
                "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'"
            )
        )
        tables = {row[0] for row in rows}

    assert {"users", "refresh_token"} <= tables


async def test_user_repository_adds_and_finds_by_email(session):
    users = SqlUserRepository(session)

    created = await users.add("user@example.com", "hash", "닉네임 1")
    found = await users.find_by_email("user@example.com")

    assert found == created
    assert (found.id, found.password_hash) == (1, "hash")
    assert await users.find_by_email("nobody@example.com") is None


async def test_duplicate_email_raises_email_taken(session):
    users = SqlUserRepository(session)
    await users.add("user@example.com", "hash", "닉네임 1")

    with pytest.raises(EmailTakenError):
        await users.add("user@example.com", "other", "닉네임 2")


async def test_synthetic_user_has_no_password_hash(session):
    await session.execute(
        text(
            "INSERT INTO users (email, password_hash, is_synthetic, nickname) "
            "VALUES ('s@x.co', NULL, true, '합성 1')"
        )
    )

    found = await SqlUserRepository(session).find_by_email("s@x.co")

    assert found.password_hash is None


async def test_refresh_token_repository_add_find_and_revoke(session):
    user = await SqlUserRepository(session).add("user@example.com", "hash", "닉네임 1")
    tokens = SqlRefreshTokenRepository(session)
    expires_at = datetime(2026, 10, 18, 12, 0, tzinfo=UTC)

    await tokens.add(user.id, "a" * 64, expires_at)
    stored = await tokens.find_by_hash("a" * 64)

    assert (stored.user_id, stored.expires_at, stored.revoked_at) == (
        user.id,
        expires_at,
        None,
    )
    revoked_at = expires_at - timedelta(days=1)
    await tokens.revoke(stored.id, revoked_at)
    assert (await tokens.find_by_hash("a" * 64)).revoked_at == revoked_at
    assert await tokens.find_by_hash("b" * 64) is None


# ---- 닉네임 (spec/features/user-onboarding.md)


async def test_user_repository_stores_nickname_and_finds_by_id(session):
    users = SqlUserRepository(session)

    created = await users.add("user@example.com", "hash", "배고픈 고양이 27")

    assert created.nickname == "배고픈 고양이 27"
    assert await users.find_by_id(created.id) == created
    assert (
        await users.find_by_email("user@example.com")
    ).nickname == "배고픈 고양이 27"
    assert await users.find_by_id(created.id + 100) is None


async def test_nickname_is_unique_ignoring_case(session):
    users = SqlUserRepository(session)
    await users.add("a@example.com", "hash", "Tasty Cat")

    with pytest.raises(NicknameTakenError):
        await users.add("b@example.com", "hash", "tasty CAT")
    assert await users.find_by_email("b@example.com") is None


async def test_email_conflict_wins_over_nickname_conflict(session):
    users = SqlUserRepository(session)
    await users.add("a@example.com", "hash", "Tasty Cat")

    with pytest.raises(EmailTakenError):
        await users.add("a@example.com", "hash", "tasty cat")


async def test_update_nickname(session):
    users = SqlUserRepository(session)
    me = await users.add("a@example.com", "hash", "Tasty Cat")
    other = await users.add("b@example.com", "hash", "졸린 판다 3")

    await users.update_nickname(me.id, "tasty cat")  # 내 닉네임의 대소문자만 바꾸기
    assert (await users.find_by_id(me.id)).nickname == "tasty cat"
    with pytest.raises(NicknameTakenError):
        await users.update_nickname(me.id, "졸린 판다 3")
    assert (await users.find_by_id(other.id)).nickname == "졸린 판다 3"


async def test_concurrent_updates_to_same_nickname_only_one_succeeds(engine):
    async with AsyncSession(engine) as setup:
        users = SqlUserRepository(setup)
        ids = [
            (await users.add(f"u{i}@example.com", "hash", f"원래 {i}")).id
            for i in range(5)
        ]
        await setup.commit()

    async def change(user_id: int, nickname: str) -> bool:
        async with AsyncSession(engine) as session:
            try:
                await SqlUserRepository(session).update_nickname(user_id, nickname)
                await asyncio.sleep(0.2)  # 커밋 전에 다른 쪽이 끼어들게 한다
                await session.commit()
                return True
            except NicknameTakenError:
                await session.rollback()
                return False

    results = await asyncio.gather(
        *(
            change(user_id, "같은 닉" if i % 2 else "같은 닉".upper())
            for i, user_id in enumerate(ids)
        )
    )

    assert results.count(True) == 1
    async with engine.connect() as conn:
        n = (
            await conn.execute(
                text("SELECT count(*) FROM users WHERE nickname = '같은 닉'")
            )
        ).scalar_one()
    assert n == 1


# ---- 만료 리프레시 토큰 정리


async def test_delete_expired_removes_only_that_users_expired_tokens(session):
    users = SqlUserRepository(session)
    me = await users.add("a@example.com", "hash", "닉 1")
    other = await users.add("b@example.com", "hash", "닉 2")
    tokens = SqlRefreshTokenRepository(session)
    now = datetime(2026, 12, 11, 12, 0, tzinfo=UTC)
    await tokens.add(me.id, "a" * 64, now - timedelta(seconds=1))
    await tokens.add(me.id, "b" * 64, now)  # 지금 만료
    await tokens.add(me.id, "c" * 64, now + timedelta(seconds=1))
    await tokens.add(other.id, "d" * 64, now - timedelta(days=1))

    await tokens.delete_expired(me.id, now)

    rows = (
        (await session.execute(text("SELECT token_hash FROM refresh_token ORDER BY 1")))
        .scalars()
        .all()
    )
    assert rows == ["c" * 64, "d" * 64]


async def test_user_repository_stores_is_test(session):
    users = SqlUserRepository(session)

    test_user = await users.add("qa@example.com", "hash", "닉네임 1", is_test=True)
    real_user = await users.add("me@gmail.com", "hash", "닉네임 2")

    rows = dict(
        (await session.execute(text("SELECT email, is_test FROM users"))).tuples().all()
    )
    assert rows == {"qa@example.com": True, "me@gmail.com": False}
    assert (await users.find_by_id(test_user.id)).is_test is True
    assert (await users.find_by_id(real_user.id)).is_test is False
