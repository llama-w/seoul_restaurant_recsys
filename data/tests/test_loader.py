import psycopg
import pytest

from seed_restaurants.generator import CATEGORY_CODES, generate_restaurants
from seed_restaurants.loader import SchemaNotReadyError, upsert_restaurants


def count(conn):
    return conn.execute("SELECT count(*) FROM restaurant").fetchone()[0]


def test_loads_all_restaurants_as_srid_4326_points(conn):
    upsert_restaurants(conn, generate_restaurants(200, seed=1))

    assert count(conn) == 200
    geom_types, srids = conn.execute(
        "SELECT array_agg(DISTINCT ST_GeometryType(geom)), array_agg(DISTINCT ST_SRID(geom)) FROM restaurant"
    ).fetchone()
    assert geom_types == ["ST_Point"]
    assert srids == [4326]
    assert (
        conn.execute(
            "SELECT count(DISTINCT source) FROM restaurant WHERE source = 'synthetic'"
        ).fetchone()[0]
        == 1
    )


def test_loading_the_same_data_again_is_idempotent(conn):
    restaurants = generate_restaurants(200, seed=1)

    upsert_restaurants(conn, restaurants)
    upsert_restaurants(conn, restaurants)

    assert count(conn) == 200


def test_reloading_with_changed_values_updates_rows(conn):
    upsert_restaurants(conn, generate_restaurants(50, seed=1))
    before = conn.execute(
        "SELECT name FROM restaurant WHERE source_id = 'syn-000001'"
    ).fetchone()[0]

    upsert_restaurants(conn, generate_restaurants(50, seed=2))
    after = conn.execute(
        "SELECT name FROM restaurant WHERE source_id = 'syn-000001'"
    ).fetchone()[0]

    assert count(conn) == 50
    assert before != after


def test_generated_categories_exist_in_place_category_table(conn):
    db_codes = {row[0] for row in conn.execute("SELECT code FROM category").fetchall()}

    assert set(CATEGORY_CODES) == db_codes


def test_raises_clear_error_when_schema_is_not_ready(postgis_url):
    admin_url, _, _ = postgis_url.rpartition("/")
    with psycopg.connect(postgis_url, autocommit=True) as admin:
        admin.execute("DROP DATABASE IF EXISTS empty_db")
        admin.execute("CREATE DATABASE empty_db")
    with (
        psycopg.connect(f"{admin_url}/empty_db") as empty,
        pytest.raises(SchemaNotReadyError, match="place"),
    ):
        upsert_restaurants(empty, generate_restaurants(5, seed=1))
