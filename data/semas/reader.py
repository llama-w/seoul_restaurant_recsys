"""소상공인 상가정보 CSV를 읽어 음식점으로 변환한다. DB를 모른다."""

import csv
import math
from collections.abc import Iterable, Iterator, Mapping
from dataclasses import dataclass
from pathlib import Path

from seed_restaurants.generator import Restaurant
from semas.mapping import category_for, is_excluded

SOURCE = "semas"
FOOD_CATEGORY = "I2"


@dataclass
class ReadStats:
    read: int = 0
    food: int = 0
    skipped_coord: int = 0
    unmapped: int = 0
    excluded: int = 0


def _clean(value: str | None) -> str | None:
    value = (value or "").strip()
    return value or None


def _coordinates(row: Mapping[str, str]) -> tuple[float, float] | None:
    try:
        lng = float(row["경도"])
        lat = float(row["위도"])
    except (KeyError, ValueError):
        return None
    if not (math.isfinite(lng) and math.isfinite(lat)):
        return None
    if not (-180 <= lng <= 180 and -90 <= lat <= 90) or (lng == 0 and lat == 0):
        return None
    return lng, lat


def parse_rows(
    rows: Iterable[Mapping[str, str]], stats: ReadStats
) -> Iterator[Restaurant]:
    for row in rows:
        stats.read += 1
        if row["상권업종대분류코드"] != FOOD_CATEGORY:
            continue
        stats.food += 1
        coordinates = _coordinates(row)
        if coordinates is None:
            stats.skipped_coord += 1
            continue
        small_code = row["상권업종소분류코드"]
        if is_excluded(small_code):
            stats.excluded += 1
            continue
        category = category_for(small_code)
        if category is None:
            stats.unmapped += 1
            category = "ETC"
        branch = _clean(row.get("지점명"))
        name = row["상호명"].strip()
        yield Restaurant(
            source=SOURCE,
            source_id=row["상가업소번호"],
            name=f"{name} {branch}" if branch else name,
            category_code=category,
            raw_category=small_code,
            road_address=_clean(row.get("도로명주소")),
            jibun_address=_clean(row.get("지번주소")),
            lng=coordinates[0],
            lat=coordinates[1],
            is_active=True,
        )


def read_csv(path: Path, stats: ReadStats) -> Iterator[Restaurant]:
    with open(path, encoding="utf-8-sig", newline="") as f:
        yield from parse_rows(csv.DictReader(f), stats)


def read_csvs(paths: Iterable[Path], stats: ReadStats) -> Iterator[Restaurant]:
    """여러 파일을 하나의 스냅샷으로 이어 읽는다."""
    for path in paths:
        yield from read_csv(path, stats)
