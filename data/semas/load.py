from collections.abc import Iterable, Iterator
from dataclasses import dataclass
from itertools import islice

import psycopg

from seed_restaurants.generator import SOURCE as SYNTHETIC_SOURCE
from seed_restaurants.generator import Restaurant
from seed_restaurants.loader import (
    SchemaNotReadyError,
    deactivate_missing,
    retire_source,
    upsert_restaurants,
)
from semas.guard import exceeds_mass_deactivation
from semas.reader import SOURCE


class MassDeactivationError(Exception):
    def __init__(self, deactivated: int, previously_active: int) -> None:
        super().__init__(
            f"폐업 처리될 semas 가게 {deactivated}개가 적재 전 활성 {previously_active}개의 20%를 넘어 "
            "적재를 되돌렸습니다. 파일을 모두 넣었는지 확인하고, 의도한 경우 --allow-mass-deactivate를 쓰세요."
        )


def _count_active(conn: psycopg.Connection, source: str) -> int:
    try:
        return conn.execute(
            "SELECT count(*) FROM restaurant WHERE source = %s AND is_active",
            (source,),
        ).fetchone()[0]
    except psycopg.errors.UndefinedTable as e:
        raise SchemaNotReadyError(
            "restaurant 테이블이 없습니다. place 앱을 먼저 실행해 Flyway 마이그레이션을 적용하세요."
        ) from e


@dataclass
class LoadReport:
    loaded: int = 0
    deactivated: int = 0
    retired_synthetic: int = 0


def _batched(items: Iterable[Restaurant], size: int) -> Iterator[list[Restaurant]]:
    iterator = iter(items)
    while batch := list(islice(iterator, size)):
        yield batch


def load(
    conn: psycopg.Connection,
    restaurants: Iterable[Restaurant],
    retire_synthetic: bool = False,
    allow_mass_deactivate: bool = False,
    batch_size: int = 5000,
) -> LoadReport:
    """한 트랜잭션에서 upsert, 폐업 처리(스냅샷에 없는 semas 행 비활성화), 선택적 합성 데이터 비활성화를 수행한다.

    restaurants 전체가 하나의 스냅샷이다. 폐업 처리가 적재 전 활성 수의 20%를 넘으면 전부 되돌린다.
    """
    report = LoadReport()
    with conn.transaction():
        previously_active = _count_active(conn, SOURCE)
        for batch in _batched(restaurants, batch_size):
            report.loaded += upsert_restaurants(conn, batch)
        report.deactivated = deactivate_missing(conn, SOURCE)
        if not allow_mass_deactivate and exceeds_mass_deactivation(
            report.deactivated, previously_active
        ):
            raise MassDeactivationError(report.deactivated, previously_active)
        if retire_synthetic:
            report.retired_synthetic = retire_source(conn, SYNTHETIC_SOURCE)
    return report
