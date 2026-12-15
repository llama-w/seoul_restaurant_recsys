import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from alembic import command
from alembic.config import Config
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession, create_async_engine

from app.adapter.outbound.persistence.oauth_attempt_repository import (
    SqlOAuthAttemptRepository,
)
from app.adapter.outbound.persistence.user_identity_repository import (
    SqlUserIdentityRepository,
)
from app.adapter.outbound.persistence.user_repository import SqlUserRepository
from tests.conftest import ROOT

NOW = datetime(2026, 12, 11, 12, 0, tzinfo=UTC)
CHALLENGE = "c" * 43


@pytest.fixture
async def session(engine):
    async with AsyncSession(engine, expire_on_commit=False) as session:
        yield session
        await session.rollback()


async def count(engine, table: str) -> int:
    async with engine.connect() as conn:
        return (await conn.execute(text(f"SELECT count(*) FROM {table}"))).scalar_one()


# ---- user_identity


async def test_first_identity_creates_user_without_email_or_password(session):
    identities = SqlUserIdentityRepository(session)

    user_id = await identities.find_or_create_user("kakao", "777", "카카오 777")

    row = (
        await session.execute(
            text(
                "SELECT email, password_hash, is_synthetic, is_test "
                "FROM users WHERE id = :id"
            ),
            {"id": user_id},
        )
    ).one()
    assert tuple(row) == (None, None, False, False)
    identity = (
        await session.execute(
            text("SELECT user_id, provider, provider_user_id FROM user_identity")
        )
    ).one()
    assert tuple(identity) == (user_id, "kakao", "777")


async def test_same_identity_returns_same_user_without_new_rows(session):
    identities = SqlUserIdentityRepository(session)

    first = await identities.find_or_create_user("kakao", "777", "카카오 777")
    second = await identities.find_or_create_user("kakao", "777", "카카오 777")
    other = await identities.find_or_create_user("kakao", "778", "카카오 778")

    assert first == second != other
    users = (await session.execute(text("SELECT count(*) FROM users"))).scalar_one()
    assert users == 2


async def test_concurrent_first_logins_create_one_user(engine):
    async def login() -> int:
        async with AsyncSession(engine) as session:
            user_id = await SqlUserIdentityRepository(session).find_or_create_user(
                "kakao",
                "999",
                "같은 닉네임",  # 닉네임까지 겹쳐도 유저는 1명
            )
            await asyncio.sleep(0.2)  # 커밋 전에 다른 쪽이 끼어들게 한다
            await session.commit()
            return user_id

    ids = await asyncio.gather(*(login() for _ in range(5)))

    assert len(set(ids)) == 1
    assert await count(engine, "users") == 1
    assert await count(engine, "user_identity") == 1


async def test_users_without_email_do_not_collide_and_email_users_still_work(session):
    identities = SqlUserIdentityRepository(session)
    users = SqlUserRepository(session)
    await identities.find_or_create_user("kakao", "1", "카카오 1")
    await identities.find_or_create_user("kakao", "2", "카카오 2")

    created = await users.add("user@example.com", "hash", "이메일 유저")

    assert await users.find_by_email("user@example.com") == created


async def test_deleting_user_cascades_to_identity_and_attempt(session):
    user_id = await SqlUserIdentityRepository(session).find_or_create_user(
        "kakao", "1", "카카오 1"
    )
    attempts = SqlOAuthAttemptRepository(session)
    await attempts.add("s" * 64, CHALLENGE, NOW + timedelta(minutes=10))
    await attempts.issue_login_code("s" * 64, "l" * 64, user_id, NOW)

    await session.execute(text("DELETE FROM users WHERE id = :id"), {"id": user_id})

    for table in ("user_identity", "oauth_attempt"):
        n = (await session.execute(text(f"SELECT count(*) FROM {table}"))).scalar_one()
        assert n == 0


# ---- oauth_attempt


async def test_attempt_add_find_issue_and_delete(session):
    attempts = SqlOAuthAttemptRepository(session)
    user_id = await SqlUserIdentityRepository(session).find_or_create_user(
        "kakao", "1", "카카오 1"
    )
    await attempts.add("s" * 64, CHALLENGE, NOW + timedelta(minutes=10))

    found = await attempts.find_by_state_hash("s" * 64)
    assert (found.challenge, found.login_code_hash, found.user_id) == (
        CHALLENGE,
        None,
        None,
    )
    assert found.expires_at == NOW + timedelta(minutes=10)

    await attempts.issue_login_code(
        "s" * 64, "l" * 64, user_id, NOW + timedelta(seconds=60)
    )
    issued = await attempts.find_by_login_code_hash("l" * 64)
    assert (issued.state_hash, issued.user_id) == ("s" * 64, user_id)
    assert issued.expires_at == NOW + timedelta(seconds=60)

    await attempts.delete("s" * 64)
    assert await attempts.find_by_state_hash("s" * 64) is None
    assert await attempts.find_by_login_code_hash("l" * 64) is None


async def test_delete_expired_keeps_live_attempts(session):
    attempts = SqlOAuthAttemptRepository(session)
    await attempts.add("a" * 64, CHALLENGE, NOW)
    await attempts.add("b" * 64, CHALLENGE, NOW + timedelta(seconds=1))

    await attempts.delete_expired(NOW)

    assert await attempts.find_by_state_hash("a" * 64) is None
    assert await attempts.find_by_state_hash("b" * 64) is not None


async def test_concurrent_state_lookups_are_serialized(engine):
    """한쪽이 state 를 잡고 있는 동안 다른 쪽은 기다렸다가, 바뀐(사용된) 행을 본다."""
    async with AsyncSession(engine) as setup:
        await SqlOAuthAttemptRepository(setup).add("s" * 64, CHALLENGE, NOW)
        user_id = await SqlUserIdentityRepository(setup).find_or_create_user(
            "kakao", "1", "카카오 1"
        )
        await setup.commit()

    order: list[str] = []
    locked = asyncio.Event()

    async def first():
        async with AsyncSession(engine) as session:
            attempts = SqlOAuthAttemptRepository(session)
            await attempts.find_by_state_hash("s" * 64)
            order.append("first locked")
            locked.set()
            await asyncio.sleep(0.3)  # 그동안 second 의 조회가 실제로 돈다
            await attempts.issue_login_code("s" * 64, "l" * 64, user_id, NOW)
            # 커밋 응답 뒤에 남기면 잠금이 풀린 second 가 먼저 기록할 수 있다
            order.append("first committing")
            await session.commit()

    async def second():
        await locked.wait()
        async with AsyncSession(engine) as session:
            found = await SqlOAuthAttemptRepository(session).find_by_state_hash(
                "s" * 64
            )
            order.append("second read")
            return found

    _, seen = await asyncio.gather(first(), second())

    assert order == ["first locked", "first committing", "second read"]
    assert seen.login_code_hash == "l" * 64


# ---- 마이그레이션


def alembic_config(url: str) -> Config:
    config = Config(str(ROOT / "alembic.ini"))
    config.set_main_option("script_location", str(ROOT / "migrations"))
    config.set_main_option("sqlalchemy.url", url)
    return config


@pytest.fixture
async def fresh_database_url(database_url):
    """같은 컨테이너의 빈 데이터베이스 (다른 테스트의 head 스키마를 건드리지 않는다)."""
    admin = create_async_engine(database_url, isolation_level="AUTOCOMMIT")
    async with admin.connect() as conn:
        await conn.execute(text("DROP DATABASE IF EXISTS migration_check"))
        await conn.execute(text("CREATE DATABASE migration_check"))
    yield database_url.rsplit("/", 1)[0] + "/migration_check"
    async with admin.connect() as conn:
        await conn.execute(text("DROP DATABASE IF EXISTS migration_check WITH (FORCE)"))
    await admin.dispose()


async def test_migration_keeps_existing_users_and_tokens(fresh_database_url):
    config = alembic_config(fresh_database_url)
    await asyncio.to_thread(command.upgrade, config, "0001")
    engine = create_async_engine(fresh_database_url)
    async with engine.begin() as conn:
        await conn.execute(
            text(
                "INSERT INTO users (email, password_hash) VALUES ('old@example.com', 'h');"
            )
        )
        await conn.execute(
            text(
                "INSERT INTO refresh_token (user_id, token_hash, expires_at) "
                "VALUES (1, :hash, now() + interval '1 day')"
            ),
            {"hash": "t" * 64},
        )

    await asyncio.to_thread(command.upgrade, config, "head")

    async with engine.connect() as conn:
        users = (
            await conn.execute(text("SELECT id, email, password_hash FROM users"))
        ).all()
        tokens = (
            await conn.execute(text("SELECT user_id, token_hash FROM refresh_token"))
        ).all()
        nullable = (
            await conn.execute(
                text(
                    "SELECT is_nullable FROM information_schema.columns "
                    "WHERE table_name = 'users' AND column_name = 'email'"
                )
            )
        ).scalar_one()
    assert [tuple(u) for u in users] == [(1, "old@example.com", "h")]
    assert [tuple(t) for t in tokens] == [(1, "t" * 64)]
    assert nullable == "YES"

    # 되돌리기: 이메일 없는 유저는 지우고 NOT NULL 로 돌아간다
    async with engine.begin() as conn:
        await conn.execute(
            text("INSERT INTO users (email, nickname) VALUES (NULL, '카카오 1')")
        )
    await engine.dispose()
    await asyncio.to_thread(command.downgrade, config, "0001")
    await asyncio.to_thread(command.upgrade, config, "head")
    engine = create_async_engine(fresh_database_url)
    async with engine.connect() as conn:
        emails = (await conn.execute(text("SELECT email FROM users"))).scalars().all()
    await engine.dispose()
    assert emails == ["old@example.com"]
