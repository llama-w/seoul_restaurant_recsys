import pytest

from seed_restaurants.generator import Restaurant, generate_restaurants
from seed_restaurants.loader import upsert_restaurants
from semas.load import MassDeactivationError, load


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

    report = load(conn, [semas("A1")], allow_mass_deactivate=True)

    assert report.deactivated == 1
    assert active(conn) == {"A1": True, "A2": False}


def test_deactivated_rows_are_reactivated_when_they_reappear(conn):
    load(conn, [semas("A1"), semas("A2")])
    load(conn, [semas("A1")], allow_mass_deactivate=True)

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


def test_loading_only_part_of_the_snapshot_fails_and_changes_nothing(conn):
    load(conn, [semas(f"S{i}") for i in range(8)] + [semas("G1"), semas("G2")])
    before = conn.execute(
        "SELECT source_id, is_active, updated_at FROM restaurant ORDER BY source_id"
    ).fetchall()

    with pytest.raises(MassDeactivationError):
        load(conn, [semas("G1"), semas("G2"), semas("G3", name="새 가게")])

    after = conn.execute(
        "SELECT source_id, is_active, updated_at FROM restaurant ORDER BY source_id"
    ).fetchall()
    assert after == before


def test_new_rows_do_not_count_toward_the_previously_active_base(conn):
    load(conn, [semas(f"S{i}") for i in range(4)])
    new_rows = [semas(f"N{i}") for i in range(100)]

    # 기존 활성 4개 중 1개(25%) 비활성화: 새 100개가 분모에 섞이면 통과해 버린다
    with pytest.raises(MassDeactivationError):
        load(conn, [semas("S0"), semas("S1"), semas("S2")] + new_rows)


def test_allow_mass_deactivate_lets_a_large_deactivation_through(conn):
    load(conn, [semas(f"S{i}") for i in range(10)])

    report = load(conn, [semas("S0")], allow_mass_deactivate=True)

    assert report.deactivated == 9
    assert active(conn)["S1"] is False


def test_a_small_deactivation_within_20_percent_passes(conn):
    load(conn, [semas(f"S{i}") for i in range(10)])

    report = load(conn, [semas(f"S{i}") for i in range(8)])

    assert report.deactivated == 2
