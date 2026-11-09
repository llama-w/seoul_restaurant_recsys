from datetime import UTC, datetime

import psycopg
import pytest

from app.adapter.outbound.persistence.postgres import PgModelRunRepository, apply_schema
from app.adapter.outbound.persistence.sim_reader import (
    PgPersonaReader,
    PgRestaurantCatalogReader,
    SimTablesMissingError,
)


def test_reads_persona_jsonb_and_catalog(interaction_table):
    pref = {"KOREAN": 0.31, "CAFE": 0.69}
    with psycopg.connect(interaction_table, autocommit=True) as conn:
        conn.execute(
            "INSERT INTO sim.persona (user_id, category_pref, price_tier, home_lng, home_lat, "
            "work_lng, work_lat, distance_sensitivity) VALUES (5, %s::jsonb, 2, 127, 37, 127, 37, 0.5)",
            ('{"KOREAN": 0.31, "CAFE": 0.69}',),
        )
        conn.execute(
            "INSERT INTO sim.restaurant_ref VALUES (20, 'CAFE', 127.1, 37.6), (10, 'KOREAN', 127.0, 37.5)"
        )
    personas = PgPersonaReader(interaction_table).read_all()
    assert personas == {5: pref}
    catalog = PgRestaurantCatalogReader(interaction_table).read_all()
    assert catalog.restaurant_ids.tolist() == [10, 20]
    assert catalog.category_codes == ["KOREAN", "CAFE"]
    assert catalog.lng.tolist() == [127.0, 127.1]
    assert catalog.lat.tolist() == [37.5, 37.6]


def test_missing_sim_tables_hint_to_load_sim_users(clean_pg):
    with pytest.raises(SimTablesMissingError, match="sim_users"):
        PgPersonaReader(clean_pg).read_all()
    with pytest.raises(SimTablesMissingError, match="sim_users"):
        PgRestaurantCatalogReader(clean_pg).read_all()


def test_model_run_insert_with_metrics(clean_pg):
    apply_schema(clean_pg)
    metrics = {"screen": {"als": {"ndcg@10": 0.25}}}
    run_id = PgModelRunRepository(clean_pg).insert(
        {"purpose": "evaluation"}, datetime(2026, 1, 1, tzinfo=UTC), metrics
    )
    with psycopg.connect(clean_pg) as conn:
        got = conn.execute(
            "SELECT metrics FROM model_run WHERE id = %s", (run_id,)
        ).fetchone()[0]
    assert got == metrics
