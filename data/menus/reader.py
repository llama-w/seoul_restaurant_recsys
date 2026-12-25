"""서울관광재단 다국어메뉴정보 CSV를 읽는다. DB를 모른다 (spec/features/place-menus.md)."""

import csv
import re
import unicodedata
from collections.abc import Iterable
from dataclasses import dataclass
from pathlib import Path

SOURCE = "seoul_tourism_2022"
MIN_PRICE = 500
MAX_PRICE = 300_000
MAX_NAME_LENGTH = 200

# 한국어 파일은 지역명이 거의 비어 있어 영어 파일의 구 이름을 쓴다
GU = {
    "Jongno-gu": "종로구",
    "Jung-gu": "중구",
    "Yongsan-gu": "용산구",
    "Seongdong-gu": "성동구",
    "Gwangjin-gu": "광진구",
    "Dongdaemun-gu": "동대문구",
    "Jungnang-gu": "중랑구",
    "Seongbuk-gu": "성북구",
    "Gangbuk-gu": "강북구",
    "Dobong-gu": "도봉구",
    "Nowon-gu": "노원구",
    "Eunpyeong-gu": "은평구",
    "Seodaemun-gu": "서대문구",
    "Mapo-gu": "마포구",
    "Yangcheon-gu": "양천구",
    "Gangseo-gu": "강서구",
    "Guro-gu": "구로구",
    "Geumcheon-gu": "금천구",
    "Yeongdeungpo-gu": "영등포구",
    "Dongjak-gu": "동작구",
    "Gwanak-gu": "관악구",
    "Seocho-gu": "서초구",
    "Gangnam-gu": "강남구",
    "Songpa-gu": "송파구",
    "Gangdong-gu": "강동구",
}

# 크기만 적혔거나 숫자뿐인 이름은 무엇을 파는지 알려 주지 않는다
_MEANINGLESS = re.compile(r"(대|중|소|특|특대|[\d,.\s]+)?")


@dataclass(frozen=True)
class Menu:
    source_id: str
    name: str
    price: int | None


@dataclass
class MenuRestaurant:
    id: str
    name: str
    branch: str
    gu: str | None
    menus: list[Menu]


def parse_price(raw: str | None) -> int | None:
    raw = (raw or "").strip()
    if not (raw.isascii() and raw.isdigit()):
        return None
    price = int(raw)
    return price if MIN_PRICE <= price <= MAX_PRICE else None


def clean_menus(menus: Iterable[Menu]) -> list[Menu]:
    """이름이 비었거나 크기·숫자뿐이거나 너무 길거나, 앞에 나온 이름과 같은 메뉴를 뺀다."""
    kept: dict[str, Menu] = {}
    for menu in menus:
        name = unicodedata.normalize("NFKC", menu.name).strip()
        if _MEANINGLESS.fullmatch(name) or len(name) > MAX_NAME_LENGTH:
            continue
        kept.setdefault(name, Menu(menu.source_id, name, menu.price))
    return list(kept.values())


def _rows(path: Path) -> Iterable[dict[str, str]]:
    with open(path, encoding="utf-8-sig", newline="") as f:
        yield from csv.DictReader(f)


def read_restaurants(korean: Path, english: Path) -> list[MenuRestaurant]:
    gu_by_id = {row["식당(ID)"]: GU.get(row["지역명"]) for row in _rows(english)}
    restaurants: dict[str, MenuRestaurant] = {}
    for row in _rows(korean):
        id = row["식당(ID)"]
        restaurant = restaurants.get(id)
        if restaurant is None:
            restaurant = restaurants[id] = MenuRestaurant(
                id=id,
                name=row["식당명"] or "",
                branch=row["지점명"] or "",
                gu=gu_by_id.get(id),
                menus=[],
            )
        restaurant.menus.append(
            Menu(row["메뉴(ID)"], row["메뉴명"] or "", parse_price(row["메뉴가격"]))
        )
    return list(restaurants.values())
