from datetime import UTC, datetime
from uuid import uuid4

import psycopg

from app.adapter.outbound.persistence.postgres import (
    PgInteractionReader,
    PgInteractionWriter,
    PgModelParamsReader,
    PgUserHistoryReader,
)
from app.application.port_out.model_params_reader import FoldInParams
from app.domain.review_event import VisitRatingChanged
from app.domain.signals import InteractionEvent
from tests.integration.test_alembic import LEGACY_DDL, alembic

T = datetime(2026, 11, 16, 3, 12, 45, tzinfo=UTC)


def review(user_id=42, restaurant_id=913, rating=5, event_id=None):
    return VisitRatingChanged(
        event_id or uuid4(), T, user_id, restaurant_id, rating, "gw-1"
    )


def test_upgrade_head_adds_event_id_with_unique_index(clean_pg):
    assert alembic(clean_pg, "upgrade", "head").returncode == 0
    with psycopg.connect(clean_pg) as conn:
        column = conn.execute(
            "SELECT data_type, is_nullable FROM information_schema.columns "
            "WHERE table_name = 'interaction' AND column_name = 'event_id'"
        ).fetchone()
        index = conn.execute(
            "SELECT indexdef FROM pg_indexes WHERE indexname = 'uq_interaction_event_id'"
        ).fetchone()
    assert column == ("uuid", "YES")
    assert index is not None and "UNIQUE" in index[0]


def test_same_event_id_twice_is_duplicate_and_null_event_ids_coexist(clean_pg):
    assert alembic(clean_pg, "upgrade", "head").returncode == 0
    writer = PgInteractionWriter(clean_pg)
    event = review()

    assert writer.insert_review(event) is True
    assert writer.insert_review(event) is False

    with psycopg.connect(clean_pg, autocommit=True) as conn:
        for _ in range(2):
            conn.execute(
                "INSERT INTO interaction (user_id, restaurant_id, event_type, rating, occurred_at) "
                "VALUES (1, 2, 'CLICK', NULL, now())"
            )
        rows = conn.execute(
            "SELECT user_id, restaurant_id, event_type, rating, occurred_at, event_id "
            "FROM interaction WHERE event_id IS NOT NULL"
        ).fetchall()
        nulls = conn.execute(
            "SELECT count(*) FROM interaction WHERE event_id IS NULL"
        ).fetchone()[0]
    assert rows == [(42, 913, "REVIEW", 5, T, event.event_id)]
    assert nulls == 2


def test_0002_on_existing_synthetic_rows_keeps_them_with_null_event_id(clean_pg):
    with psycopg.connect(clean_pg, autocommit=True) as conn:
        conn.execute(LEGACY_DDL)
        conn.execute(
            "INSERT INTO interaction (user_id, restaurant_id, event_type, rating, occurred_at) "
            "VALUES (1, 2, 'CLICK', NULL, now()), (1, 3, 'REVIEW', 4, now())"
        )
    assert alembic(clean_pg, "upgrade", "0001").returncode == 0
    assert alembic(clean_pg, "upgrade", "head").returncode == 0
    with psycopg.connect(clean_pg) as conn:
        rows = conn.execute(
            "SELECT restaurant_id, event_id FROM interaction ORDER BY restaurant_id"
        ).fetchall()
    assert rows == [(2, None), (3, None)]


def test_user_history_reads_only_that_user(rc_tables):
    writer = PgInteractionWriter(rc_tables)
    writer.insert_review(review(user_id=42, restaurant_id=1, rating=4))
    writer.insert_review(review(user_id=43, restaurant_id=2))

    history = PgUserHistoryReader(rc_tables).read_user(42)

    assert history == [InteractionEvent(42, 1, "REVIEW", 4, T, 1)]


def test_null_rating_is_stored_as_null_and_read_back_with_id(rc_tables):
    writer = PgInteractionWriter(rc_tables)
    event = review(rating=None)

    assert writer.insert_review(event) is True
    assert writer.insert_review(event) is False

    with psycopg.connect(rc_tables) as conn:
        rows = conn.execute("SELECT id, rating FROM interaction").fetchall()
    [(row_id, rating)] = rows
    assert rating is None
    expected = [InteractionEvent(42, 913, "REVIEW", None, T, row_id)]
    assert PgUserHistoryReader(rc_tables).read_user(42) == expected
    assert PgInteractionReader(rc_tables).read_all() == expected


def test_model_params_reader(rc_tables):
    with psycopg.connect(rc_tables, autocommit=True) as conn:
        full = conn.execute(
            "INSERT INTO model_run (trained_at, params) VALUES "
            '(now(), \'{"regularization": 0.01, "alpha": 10, "factors": 64}\') RETURNING id'
        ).fetchone()[0]
        partial = conn.execute(
            "INSERT INTO model_run (trained_at, params) VALUES (now(), '{\"factors\": 64}') "
            "RETURNING id"
        ).fetchone()[0]
    reader = PgModelParamsReader(rc_tables)

    assert reader.read_params(full) == FoldInParams(regularization=0.01, alpha=10.0)
    assert reader.read_params(partial) is None
    assert reader.read_params(999_999) is None
