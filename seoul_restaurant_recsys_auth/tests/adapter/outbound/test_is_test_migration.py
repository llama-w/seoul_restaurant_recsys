"""0004 is_test 마이그레이션: 테스트 도메인 이메일 계정만 true, 카카오·합성·실제 계정은 false."""

import asyncio

from alembic import command
from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine

from tests.adapter.outbound.test_kakao_persistence import (  # noqa: F401 - 픽스처
    alembic_config,
    fresh_database_url,
)


async def test_migration_fills_is_test_from_email_domain(
    fresh_database_url,  # noqa: F811
):
    config = alembic_config(fresh_database_url)
    await asyncio.to_thread(command.upgrade, config, "0003")
    engine = create_async_engine(fresh_database_url)
    emails = [
        "a@example.com",
        "b@test.local",
        "demo@tastile.local",
        "me@gmail.com",
        "x@sub.example.com",
        None,
    ]
    async with engine.begin() as conn:
        for i, email in enumerate(emails):
            await conn.execute(
                text("INSERT INTO users (email, nickname) VALUES (:e, :n)"),
                {"e": email, "n": f"n{i}"},
            )

    await asyncio.to_thread(command.upgrade, config, "head")

    async with engine.begin() as conn:
        rows = (
            await conn.execute(text("SELECT email, is_test FROM users ORDER BY id"))
        ).all()
        await conn.execute(
            text("INSERT INTO users (email, nickname) VALUES ('new@x.com', 'n9')")
        )
        default = (
            await conn.execute(
                text("SELECT is_test FROM users WHERE email = 'new@x.com'")
            )
        ).scalar_one()
    await engine.dispose()

    assert [row.is_test for row in rows] == [True, True, True, False, False, False]
    assert default is False

    # 되돌렸다 다시 올려도 된다
    await asyncio.to_thread(command.downgrade, config, "0003")
    await asyncio.to_thread(command.upgrade, config, "head")
