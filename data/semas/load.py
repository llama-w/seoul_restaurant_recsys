from collections.abc import Iterable, Iterator
from dataclasses import dataclass
from itertools import islice

import psycopg

from seed_restaurants.generator import SOURCE as SYNTHETIC_SOURCE
from seed_restaurants.generator import Restaurant
from seed_restaurants.loader import (
    deactivate_missing,
    retire_source,
    upsert_restaurants,
)
from semas.reader import SOURCE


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
    batch_size: int = 5000,
) -> LoadReport:
    """한 트랜잭션에서 upsert, 폐업 처리(스냅샷에 없는 semas 행 비활성화), 선택적 합성 데이터 비활성화를 수행한다."""
    report = LoadReport()
    with conn.transaction():
        for batch in _batched(restaurants, batch_size):
            report.loaded += upsert_restaurants(conn, batch)
        report.deactivated = deactivate_missing(conn, SOURCE)
        if retire_synthetic:
            report.retired_synthetic = retire_source(conn, SYNTHETIC_SOURCE)
    return report
