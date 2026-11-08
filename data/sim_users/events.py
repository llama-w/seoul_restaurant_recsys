"""합성 상호작용(클릭/방문/리뷰) 생성기. DB를 모르는 순수 함수만 둔다."""

import heapq
import math
import random
from collections import defaultdict
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

from sim_users.generator import Persona

# 결정성을 위해 현재 시각 대신 고정 기본값을 둔다
DEFAULT_END = datetime(2026, 1, 1, tzinfo=UTC)

KM_PER_LNG = 88.2  # 서울 위도(37.55도)에서 경도 1도
KM_PER_LAT = 111.2

# 거리 감쇠: weight = exp(-k * km), k = DECAY_BASE + DECAY_SLOPE * distance_sensitivity
DECAY_BASE = 0.1
DECAY_SLOPE = 1.5
# 감쇠가 이 값 아래로 내려가는 거리는 후보에서 제외한다 (단, 상한 적용)
NEGLIGIBLE_WEIGHT = 0.01
MAX_RADIUS_KM = 8.0
# 격자 한 칸 크기(도). 위도 기준 약 2.2km
CELL_DEGREES = 0.02
# 업종별 후보 상한. 넘으면 무작위로 줄이고 가중치를 모집단 비율로 보정한다
CANDIDATES_PER_CATEGORY = 40
# 선호도가 0이어도 접촉 가능하도록 두는 바닥값
PREF_FLOOR = 1e-9

# 선호도가 이 값 이상이면 "충분히 선호"로 본다 (p_visit, rating 포화점)
PREF_SATURATION = 0.4
P_VISIT_MIN = 0.2
P_VISIT_MAX = 0.8
P_REVIEW = 0.3
RATING_NOISE_SIGMA = 0.7
VISIT_DELAY_MAX = timedelta(days=3)
REVIEW_DELAY_MAX = timedelta(days=7)

_EVENT_ORDER = {"CLICK": 0, "VISIT": 1, "REVIEW": 2}
_POISSON_NORMAL_THRESHOLD = 30


@dataclass(frozen=True)
class RestaurantRef:
    restaurant_id: int
    category_code: str
    lng: float
    lat: float


@dataclass(frozen=True)
class Interaction:
    user_id: int
    restaurant_id: int
    event_type: str  # 'CLICK' | 'VISIT' | 'REVIEW'
    rating: int | None
    occurred_at: datetime


class _Index:
    """업종 x 격자 인덱스. 유저 주변 후보만 모으려고 쓴다."""

    def __init__(self, restaurants: list[RestaurantRef]):
        self.cells: dict[tuple[int, int], dict[str, list[RestaurantRef]]] = defaultdict(
            lambda: defaultdict(list)
        )
        self.by_category: dict[str, list[RestaurantRef]] = defaultdict(list)
        for r in restaurants:
            self.cells[self._cell(r.lng, r.lat)][r.category_code].append(r)
            self.by_category[r.category_code].append(r)
        self.total = len(restaurants)

    @staticmethod
    def _cell(lng: float, lat: float) -> tuple[int, int]:
        return (math.floor(lng / CELL_DEGREES), math.floor(lat / CELL_DEGREES))

    def near(
        self, anchors: list[tuple[float, float]], radius_km: float
    ) -> dict[str, list[RestaurantRef]]:
        cell_set: set[tuple[int, int]] = set()
        reach_lng = math.ceil(radius_km / (KM_PER_LNG * CELL_DEGREES))
        reach_lat = math.ceil(radius_km / (KM_PER_LAT * CELL_DEGREES))
        for lng, lat in anchors:
            cx, cy = self._cell(lng, lat)
            for dx in range(-reach_lng, reach_lng + 1):
                for dy in range(-reach_lat, reach_lat + 1):
                    cell_set.add((cx + dx, cy + dy))
        found: dict[str, list[RestaurantRef]] = defaultdict(list)
        for cell in sorted(cell_set):
            for category, members in self.cells.get(cell, {}).items():
                found[category].extend(members)
        return found


def _distance_km(a: tuple[float, float], lng: float, lat: float) -> float:
    return math.hypot((a[0] - lng) * KM_PER_LNG, (a[1] - lat) * KM_PER_LAT)


def _poisson(rng: random.Random, mean: float) -> int:
    if mean >= _POISSON_NORMAL_THRESHOLD:
        return max(0, round(rng.gauss(mean, math.sqrt(mean))))
    limit = math.exp(-mean)
    count, product = 0, rng.random()
    while product > limit:
        count += 1
        product *= rng.random()
    return count


def _candidates(
    rng: random.Random, index: _Index, persona: Persona, decay: float, need: int
) -> list[tuple[RestaurantRef, float]]:
    """(음식점, 모집단 보정 계수) 후보. 주변에 충분하지 않으면 전체에서 뽑는다."""
    radius = min(-math.log(NEGLIGIBLE_WEIGHT) / decay, MAX_RADIUS_KM)
    pools = index.near([persona.home, persona.work], radius)
    if sum(len(v) for v in pools.values()) < need:
        pools = index.by_category
    result = []
    for category in sorted(pools):
        members = pools[category]
        population = len(members)
        if population > CANDIDATES_PER_CATEGORY:
            members = rng.sample(members, CANDIDATES_PER_CATEGORY)
        correction = population / len(members)
        result.extend((r, correction) for r in members)
    return result


def _pick_contacts(
    rng: random.Random, index: _Index, persona: Persona, count: int
) -> list[RestaurantRef]:
    decay = DECAY_BASE + DECAY_SLOPE * persona.distance_sensitivity
    candidates = _candidates(rng, index, persona, decay, count)
    keyed = []
    for restaurant, correction in candidates:
        km = min(
            _distance_km(persona.home, restaurant.lng, restaurant.lat),
            _distance_km(persona.work, restaurant.lng, restaurant.lat),
        )
        pref = persona.category_pref.get(restaurant.category_code, 0.0) + PREF_FLOOR
        weight = pref * math.exp(-decay * km) * correction
        # 가중치 비례 비복원 추출 (Efraimidis-Spirakis): 작은 키가 먼저 뽑힌다
        keyed.append(
            (
                -math.log(1.0 - rng.random()) / weight,
                restaurant.restaurant_id,
                restaurant,
            )
        )
    return [r for _, _, r in heapq.nsmallest(count, keyed)]


def _rating(rng: random.Random, pref: float) -> int:
    strength = min(pref / PREF_SATURATION, 1.0)
    raw = 1 + 4 * strength + rng.gauss(0, RATING_NOISE_SIGMA)
    return min(5, max(1, round(raw)))


def _funnel(
    rng: random.Random,
    persona: Persona,
    restaurant: RestaurantRef,
    start: datetime,
    end: datetime,
    days: int,
) -> list[Interaction]:
    pref = persona.category_pref.get(restaurant.category_code, 0.0)
    strength = min(pref / PREF_SATURATION, 1.0)
    p_visit = P_VISIT_MIN + (P_VISIT_MAX - P_VISIT_MIN) * strength

    clicked_at = start + timedelta(seconds=rng.random() * days * 86400)
    out = [
        Interaction(
            persona.user_id, restaurant.restaurant_id, "CLICK", None, clicked_at
        )
    ]
    if rng.random() >= p_visit:
        return out
    visited_at = min(end, clicked_at + rng.random() * VISIT_DELAY_MAX)
    out.append(
        Interaction(
            persona.user_id, restaurant.restaurant_id, "VISIT", None, visited_at
        )
    )
    if rng.random() >= P_REVIEW:
        return out
    reviewed_at = min(end, visited_at + rng.random() * REVIEW_DELAY_MAX)
    out.append(
        Interaction(
            persona.user_id,
            restaurant.restaurant_id,
            "REVIEW",
            _rating(rng, pref),
            reviewed_at,
        )
    )
    return out


def generate_interactions(
    personas: list[Persona],
    restaurants: list[RestaurantRef],
    seed: int,
    *,
    mean_events: int = 30,
    end: datetime = DEFAULT_END,
    days: int = 180,
) -> list[Interaction]:
    if mean_events < 1:
        raise ValueError("mean_events must be >= 1")
    if days < 1:
        raise ValueError("days must be >= 1")
    if end.tzinfo is None:
        raise ValueError("end must be timezone-aware")
    end = end.astimezone(UTC)
    if not personas or not restaurants:
        return []
    rng = random.Random(seed)
    index = _Index(restaurants)
    start = end - timedelta(days=days)
    result: list[Interaction] = []
    for persona in personas:
        count = min(max(1, _poisson(rng, mean_events)), index.total)
        for restaurant in _pick_contacts(rng, index, persona, count):
            result.extend(_funnel(rng, persona, restaurant, start, end, days))
    result.sort(
        key=lambda i: (
            i.occurred_at,
            i.user_id,
            i.restaurant_id,
            _EVENT_ORDER[i.event_type],
        )
    )
    return result
