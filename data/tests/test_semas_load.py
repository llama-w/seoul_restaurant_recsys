from seed_restaurants.generator import Restaurant, generate_restaurants
from seed_restaurants.loader import upsert_restaurants
from semas.load import load


def semas(source_id, name="식당", lng=127.0, lat=37.5, **kwargs):
    return Restaurant(
        source_id=source_id,
        name=name,
        category_code=kwargs.pop("category_code", "KOREAN"),
        raw_category="I20101",
        lng=lng,
        lat=lat,
        is_active=True,
        source="semas",
        **kwargs,
    )


def active(conn, source="semas"):
    return dict(
        conn.execute(
            "SELECT source_id, is_active FROM restaurant WHERE source = %s", (source,)
        ).fetchall()
    )


def test_loads_rows_as_srid_4326_active_points_with_addresses(conn):
    report = load(conn, [semas("A1", road_address="도로명", jibun_address="지번")])

    assert report.loaded == 1
    srid, geom_type, is_active, road, jibun = conn.execute(
        "SELECT ST_SRID(geom), ST_GeometryType(geom), is_active, road_address, jibun_address FROM restaurant"
    ).fetchone()
    assert (srid, geom_type, is_active, road, jibun) == (
        4326,
        "ST_Point",
        True,
        "도로명",
        "지번",
    )


def test_loading_the_same_rows_twice_is_idempotent(conn):
    rows = [semas("A1"), semas("A2")]

    load(conn, rows)
    load(conn, rows)

    assert conn.execute("SELECT count(*) FROM restaurant").fetchone()[0] == 2


def test_rows_missing_from_the_new_snapshot_are_deactivated(conn):
    load(conn, [semas("A1"), semas("A2")])

    report = load(conn, [semas("A1")])

    assert report.deactivated == 1
    assert active(conn) == {"A1": True, "A2": False}


def test_deactivated_rows_are_reactivated_when_they_reappear(conn):
    load(conn, [semas("A1"), semas("A2")])
    load(conn, [semas("A1")])

    load(conn, [semas("A1"), semas("A2")])

    assert active(conn) == {"A1": True, "A2": True}


def test_other_sources_are_untouched_by_default(conn):
    upsert_restaurants(conn, generate_restaurants(10, seed=1))
    before = active(conn, "synthetic")

    report = load(conn, [semas("A1")])

    assert report.retired_synthetic == 0
    assert active(conn, "synthetic") == before


def test_retire_synthetic_deactivates_only_synthetic_rows(conn):
    upsert_restaurants(conn, generate_restaurants(10, seed=1))
    previously_active = sum(active(conn, "synthetic").values())

    report = load(conn, [semas("A1")], retire_synthetic=True)

    assert report.retired_synthetic == previously_active
    assert not any(active(conn, "synthetic").values())
    assert active(conn) == {"A1": True}


def test_loads_in_multiple_batches(conn):
    rows = [semas(f"A{i}") for i in range(25)]

    report = load(conn, rows, batch_size=10)

    assert report.loaded == 25
    assert conn.execute("SELECT count(*) FROM restaurant").fetchone()[0] == 25
