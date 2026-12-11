from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import urlsplit, urlunsplit

import psycopg
import pytest

from seed_restaurants.generator import generate_restaurants
from sim_users import loader, source
from sim_users.__main__ import build_dataset, main, parse_args, run_load, run_purge
from sim_users.events import RestaurantRef
from sim_users.generator import generate_personas

END = datetime(2026, 1, 1, tzinfo=UTC)
# interaction 의 정본은 rc Alembic 리비전이 읽는 SQL 파일들이다 (rc 코드는 import 하지 않고 파일만 읽는다).
# 0001(테이블) → 0002(event_id) 순서로 적용한다
RC_SQL_DIR = (
    Path(__file__).resolve().parents[2]
    / "seoul_restaurant_recsys_rc"
    / "migrations"
    / "sql"
)
RC_TABLES_SQL = [
    (RC_SQL_DIR / name).read_text()
    for name in ("0001_create_rc_tables.sql", "0002_add_interaction_event_id.sql")
]
REFS = [
    RestaurantRef(i, r.category_code, r.lng, r.lat)
    for i, r in enumerate(generate_restaurants(300, seed=1), start=1)
]


@pytest.fixture(scope="session")
def rc_base_url(postgis_url):
    with psycopg.connect(postgis_url, autocommit=True) as admin:
        admin.execute("CREATE DATABASE rc")
    parts = urlsplit(postgis_url)
    return urlunsplit(parts._replace(path="/rc"))


@pytest.fixture
def rc_url(rc_base_url):
    with psycopg.connect(rc_base_url, autocommit=True) as admin:
        admin.execute("DROP SCHEMA IF EXISTS sim CASCADE")
        admin.execute("DROP TABLE IF EXISTS public.interaction")
        for sql in RC_TABLES_SQL:
            admin.execute(sql)
    return rc_base_url


def load(rc_url, users, start_id=1_000_000, seed=7, refs=REFS):
    personas, interactions = build_dataset(
        refs,
        users=users,
        seed=seed,
        start_id=start_id,
        mean_events=10,
        days=30,
        end=END,
    )
    with psycopg.connect(rc_url) as conn:
        return loader.load_synthetic(conn, personas, interactions, refs)


def scalar(rc_url, sql, *params):
    with psycopg.connect(rc_url) as conn:
        return conn.execute(sql, params).fetchone()[0]


def insert_foreign(rc_url, user_ids):
    with psycopg.connect(rc_url) as conn:
        for uid in user_ids:
            conn.execute(
                "INSERT INTO public.interaction (user_id, restaurant_id, event_type, rating, occurred_at) "
                "VALUES (%s, 1, 'CLICK', NULL, now())",
                (uid,),
            )


def test_schema_and_persona_load_are_idempotent_and_roundtrip(rc_url):
    with psycopg.connect(rc_url) as conn:
        loader.apply_schema(conn)
        loader.apply_schema(conn)
    load(rc_url, 5, seed=1)
    load(rc_url, 5, seed=1)
    assert scalar(rc_url, "SELECT count(*) FROM sim.persona") == 5

    load(rc_url, 5, seed=2)
    expected = generate_personas(
        5, 2, 1_000_000, anchors=[(r.lng, r.lat) for r in REFS]
    )[0]
    with psycopg.connect(rc_url) as conn:
        pref, tier = conn.execute(
            "SELECT category_pref, price_tier FROM sim.persona WHERE user_id = 1000000"
        ).fetchone()
    assert pref == pytest.approx(expected.category_pref)
    assert tier == expected.price_tier


def test_reload_keeps_event_counts_and_foreign_rows(rc_url):
    insert_foreign(rc_url, [5, 1_000_500])
    load(rc_url, 20)
    first = scalar(
        rc_url,
        "SELECT count(*) FROM interaction WHERE user_id BETWEEN 1000000 AND 1000019",
    )
    load(rc_url, 20)
    assert (
        scalar(
            rc_url,
            "SELECT count(*) FROM interaction WHERE user_id BETWEEN 1000000 AND 1000019",
        )
        == first
        > 0
    )
    assert scalar(rc_url, "SELECT count(*) FROM interaction WHERE user_id = 5") == 1
    assert (
        scalar(rc_url, "SELECT count(*) FROM interaction WHERE user_id = 1000500") == 1
    )
    assert (
        scalar(
            rc_url,
            "SELECT count(*) FROM interaction WHERE rating IS NOT NULL AND event_type <> 'REVIEW'",
        )
        == 0
    )
    assert (
        scalar(
            rc_url,
            "SELECT count(*) FROM interaction WHERE event_type = 'REVIEW' AND (rating IS NULL OR rating NOT BETWEEN 1 AND 5)",
        )
        == 0
    )


def test_reloading_with_fewer_users_leaves_no_leftovers(rc_url):
    load(rc_url, 100)
    load(rc_url, 50)
    assert scalar(rc_url, "SELECT count(*) FROM sim.persona") == 50
    assert (
        scalar(rc_url, "SELECT count(*) FROM interaction WHERE user_id >= 1000050") == 0
    )


def test_id_conflict_aborts_and_rolls_back(rc_url):
    load(rc_url, 10, start_id=2_000_000)
    insert_foreign(rc_url, [1_000_003])
    before = (
        scalar(rc_url, "SELECT count(*) FROM sim.persona"),
        scalar(rc_url, "SELECT count(*) FROM interaction"),
        scalar(rc_url, "SELECT min(user_id) FROM sim.persona"),
    )
    with pytest.raises(loader.IdConflictError, match="1000003"):
        load(rc_url, 10, start_id=1_000_000)
    after = (
        scalar(rc_url, "SELECT count(*) FROM sim.persona"),
        scalar(rc_url, "SELECT count(*) FROM interaction"),
        scalar(rc_url, "SELECT min(user_id) FROM sim.persona"),
    )
    assert after == before


def test_purge_removes_only_roster_events_and_is_idempotent(rc_url):
    insert_foreign(rc_url, [5, 1_000_500])
    load(rc_url, 20)
    foreign = scalar(
        rc_url, "SELECT count(*) FROM interaction WHERE user_id IN (5, 1000500)"
    )

    events, personas = run_purge(rc_url=rc_url)
    assert personas == 20 and events > 0
    assert scalar(rc_url, "SELECT count(*) FROM interaction") == foreign
    assert scalar(rc_url, "SELECT to_regclass('sim.persona')") is None
    assert run_purge(rc_url=rc_url) is None


def test_source_reads_only_active_restaurants_in_id_order_and_read_only(
    conn, postgis_url
):
    conn.execute(
        "INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active) VALUES "
        "('t', 'b', 'B', 'CAFE', ST_SetSRID(ST_MakePoint(127.02, 37.51), 4326), true), "
        "('t', 'c', 'C', 'KOREAN', ST_SetSRID(ST_MakePoint(127.03, 37.52), 4326), false), "
        "('t', 'a', 'A', 'KOREAN', ST_SetSRID(ST_MakePoint(127.01, 37.50), 4326), true)"
    )
    with psycopg.connect(postgis_url) as reader:
        refs, skipped = source.fetch_active_restaurants(reader)
        with pytest.raises(psycopg.errors.ReadOnlySqlTransaction):
            reader.execute("DELETE FROM restaurant")
    assert skipped == 0
    assert [(r.category_code, r.lng, r.lat) for r in refs] == [
        ("CAFE", 127.02, 37.51),
        ("KOREAN", 127.01, 37.50),
    ]
    assert [r.restaurant_id for r in refs] == sorted(r.restaurant_id for r in refs)


def test_end_to_end_run_load_then_purge(conn, postgis_url, rc_url):
    conn.execute(
        "INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active) "
        "SELECT 't', g::text, 'n' || g, 'KOREAN', ST_SetSRID(ST_MakePoint(127.0 + g * 0.001, 37.5), 4326), true "
        "FROM generate_series(1, 50) g"
    )
    args = parse_args(["--users", "10", "--mean-events", "5", "--end", "2026-01-01"])
    result = run_load(args, place_url=postgis_url, rc_url=rc_url)
    assert result.personas == 10 and result.event_counts["CLICK"] > 0
    assert scalar(rc_url, "SELECT count(*) FROM sim.persona") == 10
    run_purge(rc_url=rc_url)
    assert scalar(rc_url, "SELECT count(*) FROM interaction") == 0
    assert scalar(postgis_url, "SELECT count(*) FROM restaurant") == 50


def test_restaurant_ref_snapshot_is_replaced_not_appended_and_purged(rc_url):
    load(rc_url, 5)
    assert scalar(rc_url, "SELECT count(*) FROM sim.restaurant_ref") == len(REFS)
    load(rc_url, 5)
    assert scalar(rc_url, "SELECT count(*) FROM sim.restaurant_ref") == len(REFS)

    first = REFS[0]
    with psycopg.connect(rc_url) as conn:
        row = conn.execute(
            "SELECT category_code, lng, lat FROM sim.restaurant_ref WHERE restaurant_id = %s",
            (first.restaurant_id,),
        ).fetchone()
    assert row == (first.category_code, first.lng, first.lat)

    load(rc_url, 5, refs=REFS[:100])  # 음식점 집합이 줄면 스냅샷도 줄어든다
    assert scalar(rc_url, "SELECT count(*) FROM sim.restaurant_ref") == 100

    run_purge(rc_url=rc_url)
    assert scalar(rc_url, "SELECT to_regclass('sim.restaurant_ref')") is None


def test_schema_sql_no_longer_owns_interaction():
    statements = "\n".join(
        line for line in loader.SCHEMA_SQL.splitlines() if not line.startswith("--")
    )
    assert "interaction" not in statements
    assert "CREATE TABLE IF NOT EXISTS sim.restaurant_ref" in loader.SCHEMA_SQL


def test_missing_interaction_table_hints_alembic(rc_url):
    with psycopg.connect(rc_url, autocommit=True) as admin:
        admin.execute("DROP TABLE public.interaction")
    with pytest.raises(
        loader.InteractionTableMissingError, match="alembic upgrade head"
    ):
        load(rc_url, 3)


# --- purge 하위 명령 (spec/features/place-taste-recommend.md "정리") ---
def test_purge_command_without_yes_only_counts_and_deletes_nothing(rc_url, capsys):
    insert_foreign(rc_url, [5])
    load(rc_url, 20)
    before = scalar(rc_url, "SELECT count(*) FROM interaction")
    reviews = scalar(
        rc_url,
        "SELECT count(*) FROM interaction WHERE user_id >= 1000000 AND event_type = 'REVIEW'",
    )

    main(["purge"], rc_url=rc_url)

    out = capsys.readouterr().out
    assert f"리뷰 {reviews}건" in out
    assert "--yes" in out
    assert scalar(rc_url, "SELECT count(*) FROM interaction") == before
    assert scalar(rc_url, "SELECT count(*) FROM sim.persona") == 20


def test_purge_command_with_yes_removes_only_ids_from_one_million_and_sim(
    rc_url, capsys
):
    # 실제 회원(100만 미만)과 명부 밖이어도 100만 이상인 가짜 기록
    insert_foreign(rc_url, [5, 999_999, 1_000_000, 3_000_000])
    load(rc_url, 20, start_id=1_000_001)
    reviews = scalar(
        rc_url,
        "SELECT count(*) FROM interaction WHERE user_id >= 1000000 AND event_type = 'REVIEW'",
    )
    others = scalar(
        rc_url,
        "SELECT count(*) FROM interaction WHERE user_id >= 1000000 AND event_type <> 'REVIEW'",
    )

    main(["purge", "--yes"], rc_url=rc_url)

    assert f"리뷰 {reviews}건, 클릭·방문 {others}건" in capsys.readouterr().out
    assert sorted(
        r[0]
        for r in psycopg.connect(rc_url)
        .execute("SELECT user_id FROM interaction")
        .fetchall()
    ) == [5, 999_999]
    assert scalar(rc_url, "SELECT to_regclass('sim.persona')") is None


def test_purge_command_twice_is_harmless(rc_url, capsys):
    insert_foreign(rc_url, [5])
    main(["purge", "--yes"], rc_url=rc_url)
    main(["purge", "--yes"], rc_url=rc_url)

    assert scalar(rc_url, "SELECT count(*) FROM interaction") == 1
    assert "sim 스키마 없음" in capsys.readouterr().out
