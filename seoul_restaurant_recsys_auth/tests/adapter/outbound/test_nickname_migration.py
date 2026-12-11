"""0003 닉네임 마이그레이션: 기존 계정 모두에 서로 다른 닉네임, 로그인 정보는 그대로."""

import asyncio

from alembic import command
from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine

from app.domain.nickname import normalize_nickname
from tests.adapter.outbound.test_kakao_persistence import (  # noqa: F401 - 픽스처
    alembic_config,
    fresh_database_url,
)


async def test_migration_gives_every_existing_user_a_distinct_valid_nickname(
    fresh_database_url,  # noqa: F811
):
    config = alembic_config(fresh_database_url)
    await asyncio.to_thread(command.upgrade, config, "0002")
    engine = create_async_engine(fresh_database_url)
    async with engine.begin() as conn:
        await conn.execute(
            text(
                "INSERT INTO users (email, password_hash) "
                "SELECT 'u' || g || '@example.com', 'h' || g FROM generate_series(1, 500) g"
            )
        )
        await conn.execute(text("INSERT INTO users (email) VALUES (NULL)"))  # 카카오
        await conn.execute(
            text(
                "INSERT INTO refresh_token (user_id, token_hash, expires_at) "
                "VALUES (1, :hash, now() + interval '1 day')"
            ),
            {"hash": "t" * 64},
        )

    await asyncio.to_thread(command.upgrade, config, "head")

    async with engine.connect() as conn:
        rows = (
            await conn.execute(
                text("SELECT id, email, password_hash, nickname FROM users ORDER BY id")
            )
        ).all()
        token_owner = (
            await conn.execute(text("SELECT user_id FROM refresh_token"))
        ).scalar_one()
    await engine.dispose()

    assert len(rows) == 501
    nicknames = [row.nickname for row in rows]
    assert all(n is not None and normalize_nickname(n) == n for n in nicknames)
    assert len({n.lower() for n in nicknames}) == 501
    assert (rows[0].email, rows[0].password_hash) == ("u1@example.com", "h1")
    assert token_owner == 1

    # 되돌렸다 다시 올려도 된다
    await asyncio.to_thread(command.downgrade, config, "0002")
    await asyncio.to_thread(command.upgrade, config, "head")
