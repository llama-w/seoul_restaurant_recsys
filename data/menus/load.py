from dataclasses import dataclass

import psycopg

from menus.matching import Store, gu_of, match
from menus.reader import SOURCE, MenuRestaurant, clean_menus
from seed_restaurants.loader import SchemaNotReadyError
from semas.reader import SOURCE as STORE_SOURCE

MIN_KEEP_RATIO = 0.8


class MenuShrinkError(Exception):
    def __init__(self, matched: int, previous: int) -> None:
        super().__init__(
            f"메뉴가 붙는 가게가 {previous}곳에서 {matched}곳으로 줄어 적재를 되돌렸습니다. "
            "파일과 상가정보 적재를 확인하고, 의도한 경우 --allow-shrink를 쓰세요."
        )


@dataclass
class LoadReport:
    read: int
    matched: int
    ambiguous: int
    not_found: int
    dropped: int
    stored: int


def _stores(conn: psycopg.Connection) -> list[Store]:
    rows = conn.execute(
        "SELECT id, name, road_address, jibun_address FROM restaurant WHERE source = %s AND is_active",
        (STORE_SOURCE,),
    )
    return [Store(id, name, gu_of(road, jibun)) for id, name, road, jibun in rows]


def _count_stores_with_menus(conn: psycopg.Connection) -> int:
    return conn.execute(
        "SELECT count(DISTINCT restaurant_id) FROM restaurant_menu WHERE source = %s",
        (SOURCE,),
    ).fetchone()[0]


def load(
    conn: psycopg.Connection,
    restaurants: list[MenuRestaurant],
    allow_shrink: bool = False,
) -> LoadReport:
    """이 출처의 메뉴를 한 트랜잭션에서 통째로 바꾼다. 붙은 가게가 이전의 80% 미만이면 되돌린다."""
    try:
        with conn.transaction():
            previous = _count_stores_with_menus(conn)
            result = match(restaurants, _stores(conn))
            conn.execute("DELETE FROM restaurant_menu WHERE source = %s", (SOURCE,))
            dropped = stored = 0
            with (
                conn.cursor() as cur,
                cur.copy(
                    "COPY restaurant_menu (restaurant_id, source, source_id, name, price, position) FROM STDIN"
                ) as copy,
            ):
                for restaurant in restaurants:
                    store_id = result.matched.get(restaurant.id)
                    if store_id is None:
                        continue
                    menus = clean_menus(restaurant.menus)
                    dropped += len(restaurant.menus) - len(menus)
                    stored += len(menus)
                    for position, menu in enumerate(menus):
                        copy.write_row(
                            (
                                store_id,
                                SOURCE,
                                menu.source_id,
                                menu.name,
                                menu.price,
                                position,
                            )
                        )
            current = _count_stores_with_menus(conn)
            if not allow_shrink and current < previous * MIN_KEEP_RATIO:
                raise MenuShrinkError(current, previous)
    except psycopg.errors.UndefinedTable as e:
        raise SchemaNotReadyError(
            "restaurant_menu 테이블이 없습니다. place 앱을 먼저 실행해 Flyway 마이그레이션을 적용하세요."
        ) from e
    return LoadReport(
        read=len(restaurants),
        matched=len(result.matched),
        ambiguous=result.ambiguous,
        not_found=result.not_found,
        dropped=dropped,
        stored=stored,
    )
