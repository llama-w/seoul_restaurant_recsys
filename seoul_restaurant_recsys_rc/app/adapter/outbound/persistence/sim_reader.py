"""sim.* 읽기. 평가 전용이라 서빙 경로가 import 하지 않는다."""

import psycopg

from app.domain.catalog import Catalog

HINT = "sim 테이블이 없다: sim_users를 (다시) 적재하세요"


class SimTablesMissingError(Exception):
    pass


def _fetch(dsn: str, sql: str) -> list[tuple]:
    try:
        with psycopg.connect(dsn) as conn:
            return conn.execute(sql).fetchall()
    except psycopg.errors.UndefinedTable as e:
        raise SimTablesMissingError(HINT) from e


class PgPersonaReader:
    def __init__(self, dsn: str):
        self._dsn = dsn

    def read_all(self) -> dict[int, dict[str, float]]:
        rows = _fetch(self._dsn, "SELECT user_id, category_pref FROM sim.persona")
        return {user_id: dict(pref) for user_id, pref in rows}


class PgRestaurantCatalogReader:
    def __init__(self, dsn: str):
        self._dsn = dsn

    def read_all(self) -> Catalog:
        rows = _fetch(
            self._dsn,
            "SELECT restaurant_id, category_code, lng, lat FROM sim.restaurant_ref",
        )
        return Catalog.from_rows(rows)
