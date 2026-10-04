from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.refresh_token_repository import (
    SqlRefreshTokenRepository,
)
from app.adapter.outbound.persistence.user_repository import SqlUserRepository
from app.application.errors import EmailTakenError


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

    created = await users.add("user@example.com", "hash")
    found = await users.find_by_email("user@example.com")

    assert found == created
    assert (found.id, found.password_hash) == (1, "hash")
    assert await users.find_by_email("nobody@example.com") is None


async def test_duplicate_email_raises_email_taken(session):
    users = SqlUserRepository(session)
    await users.add("user@example.com", "hash")

    with pytest.raises(EmailTakenError):
        await users.add("user@example.com", "other")


async def test_synthetic_user_has_no_password_hash(session):
    await session.execute(
        text(
            "INSERT INTO users (email, password_hash, is_synthetic) VALUES ('s@x.co', NULL, true)"
        )
    )

    found = await SqlUserRepository(session).find_by_email("s@x.co")

    assert found.password_hash is None


async def test_refresh_token_repository_add_find_and_revoke(session):
    user = await SqlUserRepository(session).add("user@example.com", "hash")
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
