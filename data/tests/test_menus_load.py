import psycopg
import pytest

from menus.load import MenuShrinkError, load
from menus.reader import SOURCE, Menu, MenuRestaurant
from seed_restaurants.generator import Restaurant
from seed_restaurants.loader import SchemaNotReadyError, upsert_restaurants


def store(source_id, name, source="semas", is_active=True):
    return Restaurant(
        source=source,
        source_id=source_id,
        name=name,
        category_code="KOREAN",
        raw_category="I20101",
        lng=127.0,
        lat=37.5,
        is_active=is_active,
        road_address="서울특별시 종로구 종로 1",
    )


def menus_for(name, *names):
    return MenuRestaurant(
        id=name,
        name=name,
        branch="",
        gu="종로구",
        menus=[Menu(f"{name}-{i}", n, 9000) for i, n in enumerate(names)],
    )


def stored(conn, source=SOURCE):
    return conn.execute(
        "SELECT r.name, m.name, m.price FROM restaurant_menu m JOIN restaurant r ON r.id = m.restaurant_id "
        "WHERE m.source = %s ORDER BY r.name, m.position",
        (source,),
    ).fetchall()


def test_stores_cleaned_menus_in_file_order_and_reports_counts(conn):
    upsert_restaurants(conn, [store("1", "가게1"), store("2", "가게2")])

    report = load(
        conn, [menus_for("가게1", "굴밥", "대", "굴전"), menus_for("없는집", "밥")]
    )

    assert stored(conn) == [("가게1", "굴밥", 9000), ("가게1", "굴전", 9000)]
    assert (report.read, report.matched, report.ambiguous, report.not_found) == (
        2,
        1,
        0,
        1,
    )
    assert (report.dropped, report.stored) == (1, 2)


def test_only_active_semas_stores_get_menus(conn):
    upsert_restaurants(
        conn,
        [
            store("1", "폐업집", is_active=False),
            store("2", "합성집", source="synthetic"),
        ],
    )

    load(conn, [menus_for("폐업집", "굴밥"), menus_for("합성집", "굴밥")])

    assert stored(conn) == []


def test_reload_replaces_only_this_source(conn):
    upsert_restaurants(conn, [store("1", "가게1")])
    conn.execute(
        "INSERT INTO restaurant_menu (restaurant_id, source, source_id, name, position) "
        "SELECT id, 'other', 'x', '다른 출처', 0 FROM restaurant"
    )
    load(conn, [menus_for("가게1", "굴밥", "굴전")])
    load(conn, [menus_for("가게1", "굴밥", "굴전")])

    assert len(stored(conn)) == 2
    assert stored(conn, "other") == [("가게1", "다른 출처", None)]


def test_shrinking_below_80_percent_rolls_back_unless_allowed(conn):
    names = [f"가게{i}" for i in range(5)]
    upsert_restaurants(conn, [store(n, n) for n in names])
    load(conn, [menus_for(n, "굴밥") for n in names])
    before = stored(conn)

    with pytest.raises(MenuShrinkError):
        load(conn, [menus_for(n, "굴전") for n in names[:3]])
    assert stored(conn) == before

    assert load(conn, [menus_for(n, "굴전") for n in names[:4]]).matched == 4
    load(conn, [menus_for(names[0], "굴전")], allow_shrink=True)
    assert stored(conn) == [("가게0", "굴전", 9000)]


def test_missing_table_says_to_run_place_first(postgis_url):
    with psycopg.connect(postgis_url) as conn:
        conn.execute("SET search_path TO pg_temp")
        with pytest.raises(SchemaNotReadyError):
            load(conn, [])
