"""합성 페르소나/이벤트를 rc DB에 적재하고 정리한다. 명부(sim.persona)가 합성 여부의 기준이다."""

import json
from dataclasses import dataclass
from pathlib import Path

import psycopg

from seed_restaurants.generator import CATEGORY_CODES
from sim_users.events import Interaction, RestaurantRef
from sim_users.generator import Persona

SCHEMA_SQL = (Path(__file__).parent / "schema.sql").read_text()

PURGE_EVENTS_SQL = (
    "DELETE FROM public.interaction WHERE user_id IN (SELECT user_id FROM sim.persona)"
)
DROP_SCHEMA_SQL = "DROP SCHEMA sim CASCADE"
PURGE_STATEMENTS = (PURGE_EVENTS_SQL, DROP_SCHEMA_SQL)

CONFLICT_SAMPLE_SIZE = 5

INSERT_PERSONA_SQL = (
    "INSERT INTO sim.persona (user_id, category_pref, price_tier, home_lng, home_lat, "
    "work_lng, work_lat, distance_sensitivity) VALUES (%s, %s::jsonb, %s, %s, %s, %s, %s, %s)"
)
INSERT_RESTAURANT_REF_SQL = (
    "INSERT INTO sim.restaurant_ref (restaurant_id, category_code, lng, lat) "
    "VALUES (%s, %s, %s, %s)"
)
COPY_INTERACTION_SQL = (
    "COPY public.interaction (user_id, restaurant_id, event_type, rating, occurred_at) "
    "FROM STDIN"
)


class InteractionTableMissingError(RuntimeError):
    """public.interaction 은 rc Alembic 이 만든다."""


class IdConflictError(RuntimeError):
    """만들 user_id가 명부 밖 interaction과 겹칠 때."""


def persona_row(p: Persona) -> tuple:
    # 업종 순서를 CATEGORY_CODES로 고정해 직렬화 결과가 항상 같게 한다
    pref = json.dumps({c: p.category_pref[c] for c in CATEGORY_CODES})
    return (
        p.user_id,
        pref,
        p.price_tier,
        p.home[0],
        p.home[1],
        p.work[0],
        p.work[1],
        p.distance_sensitivity,
    )


def interaction_row(i: Interaction) -> tuple:
    return (i.user_id, i.restaurant_id, i.event_type, i.rating, i.occurred_at)


def restaurant_ref_row(r: RestaurantRef) -> tuple:
    return (r.restaurant_id, r.category_code, r.lng, r.lat)


def apply_schema(conn: psycopg.Connection) -> None:
    conn.execute(SCHEMA_SQL)


def check_conflicts(conn: psycopg.Connection, user_ids: list[int]) -> None:
    rows = conn.execute(
        "SELECT DISTINCT user_id FROM public.interaction "
        "WHERE user_id = ANY(%s) AND user_id NOT IN (SELECT user_id FROM sim.persona) "
        "ORDER BY user_id LIMIT %s",
        (user_ids, CONFLICT_SAMPLE_SIZE),
    ).fetchall()
    if rows:
        sample = ", ".join(str(r[0]) for r in rows)
        raise IdConflictError(
            f"합성 user_id가 명부 밖 interaction과 겹칩니다 (예: {sample}). --start-id를 바꾸세요."
        )


def load_synthetic(
    conn: psycopg.Connection,
    personas: list[Persona],
    interactions: list[Interaction],
    refs: list[RestaurantRef],
) -> int:
    """명부 전체를 이번 결과로 교체한다. 호출자가 트랜잭션을 관리한다. 지운 이벤트 건수를 반환한다."""
    apply_schema(conn)
    if conn.execute("SELECT to_regclass('public.interaction')").fetchone()[0] is None:
        raise InteractionTableMissingError(
            "public.interaction 테이블이 없습니다. rc에서 `alembic upgrade head`를 먼저 실행하세요."
        )
    check_conflicts(conn, [p.user_id for p in personas])
    deleted = conn.execute(PURGE_EVENTS_SQL).rowcount
    conn.execute("DELETE FROM sim.persona")
    conn.execute("DELETE FROM sim.restaurant_ref")
    with conn.cursor() as cur:
        cur.executemany(INSERT_PERSONA_SQL, [persona_row(p) for p in personas])
        cur.executemany(
            INSERT_RESTAURANT_REF_SQL, [restaurant_ref_row(r) for r in refs]
        )
        with cur.copy(COPY_INTERACTION_SQL) as copy:
            for i in interactions:
                copy.write_row(interaction_row(i))
    return deleted


def purge(conn: psycopg.Connection) -> tuple[int, int] | None:
    """(지운 이벤트 수, 지운 페르소나 수). sim 스키마가 없으면 None."""
    if conn.execute("SELECT to_regclass('sim.persona')").fetchone()[0] is None:
        return None
    events = conn.execute(PURGE_EVENTS_SQL).rowcount
    personas = conn.execute("SELECT count(*) FROM sim.persona").fetchone()[0]
    conn.execute(DROP_SCHEMA_SQL)
    return events, personas


# 합성 유저 ID 는 100만부터다 (generator.DEFAULT_START_ID). 실제 회원은 100만 미만이다
SYNTHETIC_MIN_USER_ID = 1_000_000
COUNT_SYNTHETIC_SQL = (
    "SELECT event_type, count(*) FROM public.interaction "
    "WHERE user_id >= %s GROUP BY event_type"
)
DELETE_SYNTHETIC_SQL = "DELETE FROM public.interaction WHERE user_id >= %s"


@dataclass(frozen=True)
class SyntheticCounts:
    """user_id 100만 이상 이벤트의 종류별 건수와 sim.persona 수 (sim 스키마가 없으면 None)."""

    by_event_type: dict[str, int]
    personas: int | None

    @property
    def reviews(self) -> int:
        return self.by_event_type.get("REVIEW", 0)

    @property
    def others(self) -> int:
        return sum(self.by_event_type.values()) - self.reviews


def count_synthetic(conn: psycopg.Connection) -> SyntheticCounts:
    rows = conn.execute(COUNT_SYNTHETIC_SQL, (SYNTHETIC_MIN_USER_ID,)).fetchall()
    personas = None
    if conn.execute("SELECT to_regclass('sim.persona')").fetchone()[0] is not None:
        personas = conn.execute("SELECT count(*) FROM sim.persona").fetchone()[0]
    return SyntheticCounts(dict(rows), personas)


def purge_synthetic(conn: psycopg.Connection) -> SyntheticCounts:
    """user_id 100만 이상 이벤트와 sim 스키마를 지운다. 호출자가 트랜잭션을 관리한다. 지운 건수를 반환한다."""
    counts = count_synthetic(conn)
    conn.execute(DELETE_SYNTHETIC_SQL, (SYNTHETIC_MIN_USER_ID,))
    conn.execute("DROP SCHEMA IF EXISTS sim CASCADE")
    return counts
