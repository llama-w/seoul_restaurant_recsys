"""place DB에서 활성 음식점을 읽기 전용으로 가져온다. data/ 오프라인 도구에 한정한 예외다."""

import psycopg

from seed_restaurants.generator import CATEGORY_CODES
from sim_users.events import RestaurantRef

ACTIVE_RESTAURANTS_SQL = (
    "SELECT id, category_code, ST_X(geom), ST_Y(geom) "
    "FROM restaurant WHERE is_active ORDER BY id"
)


def to_refs(rows: list[tuple]) -> tuple[list[RestaurantRef], int]:
    """(id, category_code, lng, lat) 행을 변환한다. 알 수 없는 업종은 건너뛰고 건수를 함께 돌려준다."""
    refs = [RestaurantRef(*row) for row in rows if row[1] in CATEGORY_CODES]
    return refs, len(rows) - len(refs)


def fetch_active_restaurants(
    conn: psycopg.Connection,
) -> tuple[list[RestaurantRef], int]:
    # 첫 명령 전에 설정해야 이 연결의 트랜잭션이 읽기 전용이 된다
    conn.read_only = True
    return to_refs(conn.execute(ACTIVE_RESTAURANTS_SQL).fetchall())
