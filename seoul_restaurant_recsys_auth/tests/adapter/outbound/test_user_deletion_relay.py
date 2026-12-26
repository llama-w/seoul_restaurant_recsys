"""아웃박스 → Redis 스트림 auth.user-deleted (spec/features/auth-account-deletion.md)."""

import asyncio
import json
import logging
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID

import pytest
import redis.asyncio as aioredis
from jsonschema import Draft202012Validator, FormatChecker
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession
from testcontainers.community.redis import RedisContainer

from app.adapter.outbound.messaging.user_deleted_publisher import (
    STREAM,
    RedisUserDeletedPublisher,
    create_redis,
)
from app.adapter.outbound.persistence.user_deletion_outbox_repository import (
    SqlUserDeletionOutboxRepository,
)
from app.application.service.relay_user_deletions import RelayUserDeletionsService
from app.core.config import Settings
from app.domain.user_deletion import UserDeleted
from app.main import create_app

SCHEMA = json.loads(
    (
        Path(__file__).resolve().parents[4]
        / "contracts"
        / "events"
        / "auth.user-deleted.json"
    ).read_text()
)
VALIDATOR = Draft202012Validator(SCHEMA, format_checker=FormatChecker())
NOW = datetime(2026, 12, 24, 1, 2, 3, 456789, tzinfo=UTC)
DEAD_REDIS = "redis://127.0.0.1:1/0"


def event(n: int, request_id: str | None = None) -> UserDeleted:
    return UserDeleted(UUID(int=n), NOW, n, request_id)


@pytest.fixture(scope="module")
def redis_url():
    with RedisContainer("redis:7-alpine") as container:
        host = container.get_container_host_ip()
        yield f"redis://{host}:{container.get_exposed_port(6379)}/0"


@pytest.fixture
async def redis(redis_url):
    client = aioredis.Redis.from_url(redis_url)
    await client.flushall()
    yield client
    await client.aclose()


async def seed(engine, *events: UserDeleted) -> None:
    async with AsyncSession(engine) as session:
        for e in events:
            await SqlUserDeletionOutboxRepository(session).add(e)
        await session.commit()


async def relay(engine, url: str) -> int:
    client = create_redis(url)
    try:
        async with AsyncSession(engine) as session:
            count = await RelayUserDeletionsService(
                SqlUserDeletionOutboxRepository(session),
                RedisUserDeletedPublisher(client),
            ).execute()
            await session.commit()
            return count
    finally:
        await client.aclose()


async def unpublished(engine) -> list[int]:
    async with engine.connect() as conn:
        return list(
            await conn.scalars(
                text(
                    "SELECT user_id FROM user_deletion_outbox "
                    "WHERE published_at IS NULL ORDER BY id"
                )
            )
        )


async def payloads(redis) -> list[dict]:
    return [json.loads(f[b"payload"]) for _, f in await redis.xrange(STREAM)]


def test_contract_example_is_valid():
    Draft202012Validator.check_schema(SCHEMA)
    assert VALIDATOR.is_valid(SCHEMA["examples"][0])
    assert not VALIDATOR.is_valid({**SCHEMA["examples"][0], "userId": 0})


async def test_publishes_each_row_once_and_payload_matches_contract(
    engine, redis_url, redis
):
    await seed(engine, event(1, "r-1"), event(2))

    assert await relay(engine, redis_url) == 2
    assert await relay(engine, redis_url) == 0

    first, second = await payloads(redis)
    assert all(VALIDATOR.is_valid(p) for p in (first, second))
    assert first == {
        "eventId": str(UUID(int=1)),
        "occurredAt": "2026-12-24T01:02:03.456789Z",
        "userId": 1,
        "requestId": "r-1",
    }
    assert "requestId" not in second
    assert await unpublished(engine) == []


async def test_redis_down_keeps_rows_and_recovers(engine, redis_url, redis):
    await seed(engine, event(1))

    with pytest.raises(Exception):  # noqa: B017 - 어떤 연결 오류든
        await relay(engine, DEAD_REDIS)
    assert await unpublished(engine) == [1]

    assert await relay(engine, redis_url) == 1
    assert [p["userId"] for p in await payloads(redis)] == [1]


async def wait_for(condition, seconds=10):
    for _ in range(seconds * 20):
        if await condition():
            return True
        await asyncio.sleep(0.05)
    return False


async def test_app_lifespan_runs_the_relay(engine, database_url, redis_url, redis):
    await seed(engine, event(7))
    app = create_app(Settings(database_url=database_url, redis_url=redis_url))

    async with app.router.lifespan_context(app):
        assert await wait_for(lambda: redis.exists(STREAM))

    assert [p["userId"] for p in await payloads(redis)] == [7]


async def test_app_relay_survives_redis_failure(engine, database_url, caplog):
    await seed(engine, event(7))
    app = create_app(
        Settings(
            database_url=database_url,
            redis_url=DEAD_REDIS,
            user_deletion_relay_interval_seconds=0.05,
        )
    )

    def warnings():
        return [
            r
            for r in caplog.records
            if r.getMessage() == "user deletion relay failed"
            and r.levelno == logging.WARNING
        ]

    async def retried():
        return len(warnings()) >= 2

    async with app.router.lifespan_context(app):
        assert await wait_for(retried)
    assert await unpublished(engine) == [7]
