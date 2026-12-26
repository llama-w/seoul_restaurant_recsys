from datetime import UTC, datetime, timedelta
from uuid import uuid4

import numpy as np
import psycopg
from psycopg.types.json import Jsonb

from app.adapter.outbound.cache.redis_store import RedisVectorStore
from app.adapter.outbound.persistence.postgres import (
    PgDeletedUsers,
    PgInteractionWriter,
    PgModelParamsReader,
    PgUserHistoryReader,
)
from app.application.service.apply_review_event import ApplyReviewEventService
from app.application.service.rank_candidates import RankCandidatesService
from app.domain.review_event import VisitRatingChanged
from app.domain.vectors import decode_vector

T = datetime(2026, 11, 16, 3, 12, 45, tzinfo=UTC)
FACTORS = 8
RUN = 3


def _setup_run_3(rc_tables, raw_redis):
    """학습 배치 어댑터(write_version, switch_current)로 run 3 을 쓰고 model_run 3 을 만든다."""
    with psycopg.connect(rc_tables, autocommit=True) as conn:
        conn.execute(
            "INSERT INTO model_run (id, trained_at, params) OVERRIDING SYSTEM VALUE "
            "VALUES (%s, now(), %s)",
            (RUN, Jsonb({"regularization": 0.01, "alpha": 10, "factors": FACTORS})),
        )
    rng = np.random.default_rng(0)
    store = RedisVectorStore(raw_redis)
    items = [10, 11, 12, 13, 14]
    store.write_version(
        RUN,
        [1000000],
        rng.normal(size=(1, FACTORS)).astype(np.float32),
        items,
        rng.normal(size=(len(items), FACTORS)).astype(np.float32),
    )
    store.switch_current(RUN)
    return store, items


def _service(rc_tables, store):
    return ApplyReviewEventService(
        interactions=PgInteractionWriter(rc_tables),
        history=PgUserHistoryReader(rc_tables),
        current=store,
        items=store,
        params=PgModelParamsReader(rc_tables),
        vectors=store,
        deleted=PgDeletedUsers(rc_tables),
        deleter=store,
    )


def test_store_loads_items_and_writes_one_user_vector(rc_tables, raw_redis):
    store, items = _setup_run_3(rc_tables, raw_redis)

    model = store.load_items(RUN)
    vector = np.arange(FACTORS, dtype=np.float32)
    store.write_user_vector(RUN, 77, vector)

    assert sorted(model.restaurant_ids) == items
    assert model.vectors.shape == (len(items), FACTORS)
    assert model.vectors.dtype == np.float32
    row = model.restaurant_ids.index(12)
    np.testing.assert_array_equal(
        model.vectors[row], decode_vector(raw_redis.hget(f"rc:model:{RUN}:items", "12"))
    )
    np.testing.assert_array_equal(decode_vector(store.user_vector(RUN, 77)), vector)


def test_new_user_review_creates_vector_and_rank_turns_als(rc_tables, raw_redis):
    store, items = _setup_run_3(rc_tables, raw_redis)
    rank = RankCandidatesService(store)
    new_user = 555
    assert rank.rank(new_user, items).strategy == "popularity"

    result = _service(rc_tables, store).apply(
        VisitRatingChanged(uuid4(), T, new_user, 12, 5, "it-1")
    )

    assert result.runs == [RUN]
    raw = raw_redis.hget(f"rc:model:{RUN}:users", str(new_user))
    assert raw is not None and len(raw) == 4 * FACTORS
    ranked = rank.rank(new_user, items)
    assert ranked.strategy == "als"
    assert ranked.model_run_id == RUN
    assert sorted(ranked.ranked_ids) == items


def test_null_rating_of_only_review_deletes_vector_and_rank_turns_popularity(
    rc_tables, raw_redis
):
    store, items = _setup_run_3(rc_tables, raw_redis)
    rank = RankCandidatesService(store)
    service = _service(rc_tables, store)
    service.apply(VisitRatingChanged(uuid4(), T, 555, 12, 5))
    assert rank.rank(555, items).strategy == "als"

    result = service.apply(
        VisitRatingChanged(uuid4(), T + timedelta(minutes=1), 555, 12, None)
    )

    assert result.vector_deleted is True
    assert raw_redis.hget(f"rc:model:{RUN}:users", "555") is None
    assert rank.rank(555, items).strategy == "popularity"
