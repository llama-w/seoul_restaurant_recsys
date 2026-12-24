"""메뉴 파일의 식당을 우리 가게와 구·이름으로 맞춘다. 양쪽 모두 한 곳일 때만 붙인다."""

import re
import unicodedata
from collections import Counter, defaultdict
from collections.abc import Iterable
from dataclasses import dataclass, field

from menus.reader import MenuRestaurant

SEOUL = "서울특별시"


@dataclass(frozen=True)
class Store:
    id: int
    name: str
    gu: str | None


@dataclass
class MatchResult:
    matched: dict[str, int] = field(default_factory=dict)
    ambiguous: int = 0
    not_found: int = 0


def gu_of(road_address: str | None, jibun_address: str | None) -> str | None:
    """서울 주소의 구. 중구처럼 다른 시에도 있는 이름이 섞이지 않게 서울만 본다."""
    parts = (road_address or jibun_address or "").split()
    return parts[1] if len(parts) > 1 and parts[0] == SEOUL else None


def _normalize(name: str) -> str:
    name = re.sub(r"\(.*?\)", "", unicodedata.normalize("NFKC", name).lower())
    return re.sub(r"[^0-9a-z가-힣]", "", name)


def _key(name: str) -> str:
    return re.sub(r"(본점|직영점|점)$", "", _normalize(name))


def match(
    restaurants: Iterable[MenuRestaurant], stores: Iterable[Store]
) -> MatchResult:
    by_name: dict[tuple[str, str], list[int]] = defaultdict(list)
    brands: set[tuple[str, str]] = set()
    for store in stores:
        if store.gu is None:
            continue
        by_name[store.gu, _key(store.name)].append(store.id)
        # 우리 이름은 "상호 지점"이라 띄어쓰기 앞부분이 상호일 수 있다 (애매함과 못 찾음을 나눌 때만 쓴다)
        words = store.name.split()
        brands.update(
            (store.gu, _normalize(" ".join(words[:n])))
            for n in range(1, len(words) + 1)
        )

    result = MatchResult()
    candidates: dict[str, int] = {}
    for restaurant in restaurants:
        key = _key(restaurant.name + restaurant.branch)
        if restaurant.gu is None or not key:
            result.not_found += 1
            continue
        found = by_name.get((restaurant.gu, key), [])
        if len(found) == 1:
            candidates[restaurant.id] = found[0]
        elif found or (restaurant.gu, _normalize(restaurant.name)) in brands:
            result.ambiguous += 1
        else:
            result.not_found += 1

    claims = Counter(candidates.values())
    result.matched = {id: s for id, s in candidates.items() if claims[s] == 1}
    result.ambiguous += len(candidates) - len(result.matched)
    return result
