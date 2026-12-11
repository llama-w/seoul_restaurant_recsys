import json
from datetime import UTC, datetime

import pytest

from seed_restaurants.db import connection_url
from seed_restaurants.generator import CATEGORY_CODES
from sim_users import loader, source
from sim_users.__main__ import (
    NoRestaurantsError,
    build_dataset,
    parse_args,
    parse_purge_args,
    run_load,
    run_purge,
)
from sim_users.events import Interaction, RestaurantRef, generate_interactions
from sim_users.generator import generate_personas


def test_rc_url_accepts_jdbc_and_drops_query(monkeypatch):
    monkeypatch.setenv("RC_DB_URL", "jdbc:postgresql://h:5432/rc?x=y")

    assert connection_url("RC_DB_URL", "rc") == "postgresql://h:5432/rc"


def test_rc_url_defaults_to_postgres_env_and_rc_database(monkeypatch):
    monkeypatch.delenv("RC_DB_URL", raising=False)
    monkeypatch.setenv("POSTGRES_USER", "u")
    monkeypatch.setenv("POSTGRES_PASSWORD", "p")

    assert connection_url("RC_DB_URL", "rc") == "postgresql://u:p@localhost:5432/rc"


# --- 인자 파싱 ---
def test_defaults_when_only_end_given():
    args = parse_args(["--end", "2026-10-01"])
    assert (args.users, args.seed, args.start_id) == (10000, 42, 1_000_000)
    assert (args.mean_events, args.days) == (30, 180)
    assert args.purge is False


def test_missing_end_exits_with_code_2():
    with pytest.raises(SystemExit) as e:
        parse_args([])
    assert e.value.code == 2


def test_naive_end_is_interpreted_as_utc():
    assert parse_args(["--end", "2026-10-01"]).end == datetime(2026, 10, 1, tzinfo=UTC)


@pytest.mark.parametrize("flag", ["--users", "--mean-events", "--days"])
def test_zero_value_exits_with_code_2(flag):
    with pytest.raises(SystemExit) as e:
        parse_args(["--end", "2026-10-01", flag, "0"])
    assert e.value.code == 2


def test_purge_alone_does_not_require_end():
    assert parse_args(["--purge"]).purge is True


@pytest.mark.parametrize("extra", [["--users", "5"], ["--end", "2026-10-01"]])
def test_purge_with_load_arguments_exits_with_code_2(extra):
    with pytest.raises(SystemExit) as e:
        parse_args(["--purge", *extra])
    assert e.value.code == 2


# --- 행 변환 ---
def test_persona_row_unpacks_coordinates_and_category_json():
    p = generate_personas(1, seed=1, anchors=ANCHORS)[0]
    row = loader.persona_row(p)
    assert row[0] == p.user_id
    assert json.loads(row[1]).keys() == set(CATEGORY_CODES)
    assert row[2:] == (
        p.price_tier,
        p.home[0],
        p.home[1],
        p.work[0],
        p.work[1],
        p.distance_sensitivity,
    )


def test_persona_row_is_byte_identical_across_calls():
    p = generate_personas(1, seed=1, anchors=ANCHORS)[0]
    assert loader.persona_row(p) == loader.persona_row(p)
    assert (
        loader.persona_row(p)[1]
        == loader.persona_row(generate_personas(1, seed=1, anchors=ANCHORS)[0])[1]
    )


def test_interaction_row_column_order_and_null_rating():
    at = datetime(2026, 1, 1, tzinfo=UTC)
    assert loader.interaction_row(Interaction(7, 9, "REVIEW", 4, at)) == (
        7,
        9,
        "REVIEW",
        4,
        at,
    )
    assert loader.interaction_row(Interaction(7, 9, "CLICK", None, at)) == (
        7,
        9,
        "CLICK",
        None,
        at,
    )


def test_to_refs_orders_lng_lat_and_skips_unknown_categories():
    rows = [(1, "KOREAN", 127.0, 37.5), (2, "MARTIAN", 127.1, 37.6)]
    refs, skipped = source.to_refs(rows)
    assert refs == [RestaurantRef(1, "KOREAN", 127.0, 37.5)]
    assert skipped == 1


# --- 데이터셋 조립 ---
REFS = [RestaurantRef(i, "KOREAN", 127.0 + i * 0.001, 37.5) for i in range(1, 30)]
ANCHORS = [(r.lng, r.lat) for r in REFS]
PARAMS = {
    "users": 20,
    "seed": 3,
    "start_id": 100,
    "mean_events": 5,
    "days": 30,
    "end": datetime(2026, 1, 1, tzinfo=UTC),
}


def test_build_dataset_is_reproducible():
    assert build_dataset(REFS, **PARAMS) == build_dataset(REFS, **PARAMS)


def test_build_dataset_uses_seed_plus_one_for_events():
    personas, interactions = build_dataset(REFS, **PARAMS)
    assert personas == generate_personas(20, 3, 100, anchors=ANCHORS)
    expected = generate_interactions(
        personas,
        REFS,
        4,
        mean_events=5,
        end=PARAMS["end"],
        days=30,
    )
    assert interactions == expected
    assert interactions != generate_interactions(
        personas, REFS, 3, mean_events=5, end=PARAMS["end"], days=30
    )


# --- SQL 문구 ---
def test_restaurant_query_is_read_only_select_of_active_ordered_by_id():
    sql = source.ACTIVE_RESTAURANTS_SQL.upper()
    assert sql.lstrip().startswith("SELECT")
    assert "IS_ACTIVE" in sql and "ORDER BY ID" in sql
    assert not any(w in sql for w in ("INSERT", "UPDATE", "DELETE"))


def test_purge_sql_deletes_by_roster_and_drops_schema_last():
    events_sql = " ".join(loader.PURGE_EVENTS_SQL.split())
    assert "user_id IN (SELECT user_id FROM sim.persona)" in events_sql
    assert ">=" not in events_sql and "BETWEEN" not in events_sql.upper()
    assert loader.PURGE_STATEMENTS[-1] == "DROP SCHEMA sim CASCADE"


# --- fake 연결로 흐름 확인 ---
class FakeConn:
    def __init__(self, rows=None):
        self.rows = rows if rows is not None else []
        self.executed: list[str] = []
        self.read_only = False

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False

    def execute(self, sql, params=None):
        self.executed.append(sql)
        return self

    def fetchall(self):
        return self.rows

    def fetchone(self):
        return self.rows[0] if self.rows else None


def test_no_active_restaurants_fails_without_touching_rc():
    place, urls = FakeConn(rows=[]), []

    def connect(url):
        urls.append(url)
        return place

    args = parse_args(["--end", "2026-10-01"])
    with pytest.raises(NoRestaurantsError):
        run_load(args, place_url="place-url", rc_url="rc-url", connect=connect)
    assert urls == ["place-url"]
    assert all(s.lstrip().upper().startswith("SELECT") for s in place.executed)


def test_purge_never_connects_to_place():
    rc, urls = FakeConn(rows=[(None,)]), []

    def connect(url):
        urls.append(url)
        return rc

    assert run_purge(rc_url="rc-url", connect=connect) is None
    assert urls == ["rc-url"]


def test_restaurant_ref_row_column_order_is_id_category_lng_lat():
    ref = RestaurantRef(12, "CAFE", 127.02, 37.51)
    assert loader.restaurant_ref_row(ref) == (12, "CAFE", 127.02, 37.51)


# --- purge 하위 명령 ---
def test_purge_command_defaults_to_dry_run_and_yes_confirms():
    assert parse_purge_args([]).yes is False
    assert parse_purge_args(["--yes"]).yes is True


def test_purge_command_rejects_load_arguments():
    with pytest.raises(SystemExit) as e:
        parse_purge_args(["--users", "3"])
    assert e.value.code == 2
