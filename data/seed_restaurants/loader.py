"""생성한 음식점을 place DB에 upsert한다. 스키마는 place의 Flyway가 소유하며 여기서는 사용만 한다."""

import psycopg

from seed_restaurants.generator import Restaurant

UPSERT_SQL = """
INSERT INTO restaurant (source, source_id, name, category_code, raw_category, road_address, jibun_address, geom, is_active)
VALUES (%s, %s, %s, %s, %s, %s, %s, ST_SetSRID(ST_MakePoint(%s, %s), 4326), %s)
ON CONFLICT (source, source_id) DO UPDATE SET
    name = EXCLUDED.name,
    category_code = EXCLUDED.category_code,
    raw_category = EXCLUDED.raw_category,
    road_address = EXCLUDED.road_address,
    jibun_address = EXCLUDED.jibun_address,
    geom = EXCLUDED.geom,
    is_active = EXCLUDED.is_active,
    updated_at = now()
"""


class SchemaNotReadyError(RuntimeError):
    """place 스키마(Flyway 마이그레이션)가 아직 적용되지 않았을 때."""


def upsert_restaurants(conn: psycopg.Connection, restaurants: list[Restaurant]) -> int:
    rows = [
        (
            r.source,
            r.source_id,
            r.name,
            r.category_code,
            r.raw_category,
            r.road_address,
            r.jibun_address,
            r.lng,
            r.lat,
            r.is_active,
        )
        for r in restaurants
    ]
    try:
        with conn.cursor() as cur:
            cur.executemany(UPSERT_SQL, rows)
    except psycopg.errors.UndefinedTable as e:
        raise SchemaNotReadyError(
            "restaurant 테이블이 없습니다. place 앱을 먼저 실행해 Flyway 마이그레이션을 적용하세요."
        ) from e
    return len(rows)


def deactivate_missing(conn: psycopg.Connection, source: str) -> int:
    """같은 트랜잭션에서 upsert되지 않은(updated_at이 트랜잭션 시작보다 이른) 활성 행을 비활성화한다."""
    with conn.cursor() as cur:
        cur.execute(
            "UPDATE restaurant SET is_active = false, updated_at = now() "
            "WHERE source = %s AND is_active AND updated_at < now()",
            (source,),
        )
        return cur.rowcount


def retire_source(conn: psycopg.Connection, source: str) -> int:
    with conn.cursor() as cur:
        cur.execute(
            "UPDATE restaurant SET is_active = false, updated_at = now() WHERE source = %s AND is_active",
            (source,),
        )
        return cur.rowcount
