"""탈퇴 이벤트 → interaction·유저 벡터 삭제, 늦은 리뷰와 학습이 되살리지 않는다. 실제 Postgres·Redis."""

import asyncio
import json
from dataclasses import replace
from uuid import UUID

import numpy as np
import psycopg

from app.adapter.outbound.cache.redis_store import RedisVectorStore
from app.adapter.outbound.factorization.implicit_trainer import ImplicitFactorTrainer
from app.adapter.outbound.persistence.postgres import (
    PgDeletedUsers,
    PgInteractionReader,
    PgModelRunRepository,
)
from app.application.service.delete_user_data import DeleteUserDataService
from app.application.service.train_als import TrainAlsService
from app.domain.params import AlsParams
from tests.integration.test_review_events_redis import _setup_run_3
from tests.integration.test_worker_stream import (  # noqa: F401 - 픽스처
    EXAMPLE,
    STREAM,
    _run_until,
    settings,
)

DELETED = "auth.user-deleted"
A, B = 42, 43


def _seed(db_url, *user_ids):
    with psycopg.connect(db_url, autocommit=True) as conn:
        for user_id in user_ids:
            for restaurant_id in (10, 11):
                conn.execute(
                    "INSERT INTO interaction "
                    "(user_id, restaurant_id, event_type, rating, occurred_at) "
                    "VALUES (%s, %s, 'REVIEW', 5, now())",
                    (user_id, restaurant_id),
                )


def _users(db_url, table="interaction"):
    with psycopg.connect(db_url) as conn:
        return [
            r[0]
            for r in conn.execute(f"SELECT DISTINCT user_id FROM {table} ORDER BY 1")
        ]


def _publish_deletion(raw_redis, user_id):
    payload = {
        "eventId": "0f8b2f5e-3c41-4a55-9d0e-6f1f0f6f7a11",
        "occurredAt": "2026-12-24T01:00:00Z",
        "userId": user_id,
    }
    raw_redis.xadd(DELETED, {"payload": json.dumps(payload)})


def _publish_review(raw_redis, user_id, n):
    payload = {**EXAMPLE, "userId": user_id, "eventId": str(UUID(int=n))}
    raw_redis.xadd(STREAM, {"payload": json.dumps(payload)})


def _drained(raw_redis, stream, entries):
    groups = raw_redis.xinfo_groups(stream) if raw_redis.exists(stream) else []
    return bool(groups) and (groups[0]["entries-read"], groups[0]["pending"]) == (
        entries,
        0,
    )


async def _noop(worker):
    pass


def test_worker_deletes_rows_and_vectors_of_every_run_for_that_user_only(
    settings,  # noqa: F811
    raw_redis,
):
    _seed(settings.db_url, A, B)
    store, _ = _setup_run_3(settings.db_url, raw_redis)
    for run_id in (2, 3):
        for user_id in (A, B):
            store.write_user_vector(run_id, user_id, np.ones(8, dtype=np.float32))
    _publish_deletion(raw_redis, A)
    _publish_deletion(raw_redis, A)  # 같은 이벤트가 다시 와도 결과가 같다

    assert asyncio.run(
        _run_until(settings, lambda: _drained(raw_redis, DELETED, 2), during=_noop)
    )

    assert _users(settings.db_url) == [B]
    assert _users(settings.db_url, "deleted_user") == [A]
    for run_id in (2, 3):
        assert store.user_vector(run_id, A) is None
        assert store.user_vector(run_id, B) is not None


def test_review_arriving_after_deletion_is_skipped(settings, raw_redis, caplog):  # noqa: F811
    caplog.set_level("INFO")
    store, _ = _setup_run_3(settings.db_url, raw_redis)
    PgDeletedUsers(settings.db_url).delete_user(A)
    _publish_review(raw_redis, A, 1)

    assert asyncio.run(_run_until(settings, lambda: _drained(raw_redis, STREAM, 1)))

    assert _users(settings.db_url) == []
    assert store.user_vector(3, A) is None
    assert [
        r.reason for r in caplog.records if r.getMessage() == "review event skipped"
    ] == ["deleted-user"]


def test_failed_deletion_is_retried_from_pending(settings, raw_redis):  # noqa: F811
    _seed(settings.db_url, A)
    with psycopg.connect(settings.db_url, autocommit=True) as conn:
        conn.execute("ALTER TABLE deleted_user RENAME TO broken")  # 예상 못 한 오류
    _publish_deletion(raw_redis, A)

    async def repair(worker):
        while not raw_redis.exists(DELETED) or not raw_redis.xinfo_groups(DELETED):
            await asyncio.sleep(0.05)
        while raw_redis.xinfo_groups(DELETED)[0]["pending"] != 1:
            await asyncio.sleep(0.05)
        await asyncio.sleep(0.5)
        assert _users(settings.db_url) == [A]
        with psycopg.connect(settings.db_url, autocommit=True) as conn:
            conn.execute("ALTER TABLE broken RENAME TO deleted_user")

    assert asyncio.run(
        _run_until(
            replace(settings, claim_min_idle_ms=100, claim_interval_seconds=0.5),
            lambda: _drained(raw_redis, DELETED, 1),
            during=repair,
        )
    )
    assert _users(settings.db_url) == []


def test_training_that_read_before_withdrawal_does_not_bring_the_vector_back(
    rc_tables, raw_redis
):
    _seed(rc_tables, A, B)
    store = RedisVectorStore(raw_redis)
    deleted = PgDeletedUsers(rc_tables)

    class WithdrawDuringTraining(ImplicitFactorTrainer):
        def train(self, matrix, params):
            DeleteUserDataService(deleted, store).delete(A)
            return super().train(matrix, params)

    result = TrainAlsService(
        reader=PgInteractionReader(rc_tables),
        trainer=WithdrawDuringTraining(),
        runs=PgModelRunRepository(rc_tables),
        store=store,
        deleted=deleted,
        libs={"implicit": "x", "numpy": "y"},
    ).run(AlsParams(factors=4))

    assert store.current_run_id() == result.run_id
    assert store.user_vector(result.run_id, A) is None
    assert store.user_vector(result.run_id, B) is not None
