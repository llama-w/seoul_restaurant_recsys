"""합성 유저 페르소나 생성기. DB를 모르는 순수 함수만 둔다."""

import random
from dataclasses import dataclass

from seed_restaurants.generator import (
    CATEGORY_CODES,
    CATEGORY_WEIGHTS,
    HOTSPOTS,
    SEOUL_BOUNDS,
    Hotspot,
)

DEFAULT_START_ID = 1_000_000

# 디리클레 집중도(합). 작을수록 소수 업종에 취향이 쏠린다
ALPHA_RANGE = (1.0, 3.0)


@dataclass(frozen=True)
class Persona:
    user_id: int
    category_pref: dict[str, float]
    price_tier: int
    home: tuple[float, float]
    work: tuple[float, float]
    distance_sensitivity: float


def _category_pref(rng: random.Random) -> dict[str, float]:
    total_weight = sum(CATEGORY_WEIGHTS.values())
    alpha = rng.uniform(*ALPHA_RANGE)
    while True:
        # 평균이 CATEGORY_WEIGHTS 비율인 Dirichlet(alpha * w)
        gammas = [
            rng.gammavariate(alpha * CATEGORY_WEIGHTS[c] / total_weight, 1.0)
            for c in CATEGORY_CODES
        ]
        total = sum(gammas)
        # 작은 형상 모수에서 감마가 전부 0으로 언더플로할 수 있다
        if total > 0:
            return {c: g / total for c, g in zip(CATEGORY_CODES, gammas)}


def _in_bounds(lng: float, lat: float) -> bool:
    min_lng, min_lat, max_lng, max_lat = SEOUL_BOUNDS
    return min_lng <= lng <= max_lng and min_lat <= lat <= max_lat


def _draw_point(rng: random.Random, spot: Hotspot) -> tuple[float, float]:
    while True:
        lng = rng.gauss(spot.lng, spot.sigma)
        lat = rng.gauss(spot.lat, spot.sigma)
        if _in_bounds(lng, lat):
            return (lng, lat)


def _pick_hotspot(rng: random.Random, exclude: Hotspot | None = None) -> Hotspot:
    candidates = [h for h in HOTSPOTS if h is not exclude]
    return rng.choices(candidates, weights=[h.weight for h in candidates])[0]


def generate_personas(
    count: int, seed: int, start_id: int = DEFAULT_START_ID
) -> list[Persona]:
    if count < 0:
        raise ValueError("count must be >= 0")
    rng = random.Random(seed)
    personas = []
    for i in range(count):
        home_spot = _pick_hotspot(rng)
        work_spot = _pick_hotspot(rng, exclude=home_spot)
        personas.append(
            Persona(
                user_id=start_id + i,
                category_pref=_category_pref(rng),
                price_tier=rng.randint(1, 3),
                home=_draw_point(rng, home_spot),
                work=_draw_point(rng, work_spot),
                distance_sensitivity=rng.random(),
            )
        )
    return personas
