from datetime import UTC, datetime

import psycopg
import pytest

from app.adapter.outbound.persistence.postgres import (
    InteractionTableMissingError,
    PgInteractionReader,
    PgModelRunRepository,
    SchemaNotMigratedError,
    require_tables,
)

T = datetime(2026, 1, 1, 12, tzinfo=UTC)


def test_model_run_roundtrip(rc_tables):
    clean_pg = rc_tables
    repo = PgModelRunRepository(clean_pg)
    params = {
        "purpose": "serving",
        "factors": 64,
        "weights": {"review_bonus": {"3": 1}},
    }
    run_id = repo.insert(params, T)
    with psycopg.connect(clean_pg) as conn:
        row = conn.execute(
            "SELECT trained_at, params, metrics FROM model_run WHERE id = %s", (run_id,)
        ).fetchone()
    assert row[0] == T
    assert row[1] == params
    assert row[2] is None
    with psycopg.connect(clean_pg, autocommit=True) as conn:
        conn.execute(
            "UPDATE model_run SET metrics = %s::jsonb WHERE id = %s",
            ('{"ndcg@10": 0.1}', run_id),
        )
        assert conn.execute(
            "SELECT metrics FROM model_run WHERE id = %s", (run_id,)
        ).fetchone()[0] == {"ndcg@10": 0.1}
    repo.delete(run_id)
    with psycopg.connect(clean_pg) as conn:
        assert conn.execute("SELECT count(*) FROM model_run").fetchone()[0] == 0


def test_reader_returns_tz_aware_rows_and_rating_only_for_review(interaction_table):
    with psycopg.connect(interaction_table, autocommit=True) as conn:
        conn.execute(
            """INSERT INTO public.interaction (user_id, restaurant_id, event_type, rating, occurred_at)
               VALUES (1, 10, 'CLICK', NULL, '2026-01-01T00:00:00+09'),
                      (1, 10, 'VISIT', NULL, '2026-01-02T00:00:00Z'),
                      (1, 10, 'REVIEW', 4, '2026-01-03T00:00:00Z'),
                      (2, 11, 'REVIEW', NULL, '2026-01-04T00:00:00Z')"""
        )
    events = PgInteractionReader(interaction_table).read_all()
    assert len(events) == 4
    assert all(e.occurred_at.tzinfo is not None for e in events)
    by_type = {(e.user_id, e.event_type): e for e in events}
    assert by_type[(1, "CLICK")].rating is None
    assert by_type[(1, "VISIT")].rating is None
    assert by_type[(1, "REVIEW")].rating == 4
    assert by_type[(2, "REVIEW")].rating is None


def test_reader_missing_table_hints_alembic(clean_pg):
    with pytest.raises(InteractionTableMissingError, match="alembic upgrade head"):
        PgInteractionReader(clean_pg).read_all()


def test_require_tables_hints_alembic_when_missing_then_passes(clean_pg, rc_tables):
    # rc_tables 가 이미 적용돼 있으므로 먼저 통과를 확인하고, 테이블을 지운 뒤 오류를 확인한다
    require_tables(rc_tables)
    with psycopg.connect(rc_tables, autocommit=True) as conn:
        conn.execute("DROP TABLE model_run")
    with pytest.raises(SchemaNotMigratedError, match="alembic upgrade head"):
        require_tables(rc_tables)
