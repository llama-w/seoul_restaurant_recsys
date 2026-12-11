"""합성 유저 페르소나 생성기. DB를 모르는 순수 함수만 둔다."""

import random
from collections.abc import Sequence
from dataclasses import dataclass

from seed_restaurants.generator import CATEGORY_CODES, CATEGORY_WEIGHTS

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


def _pick_home_and_work(
    rng: random.Random, anchors: Sequence[tuple[float, float]]
) -> tuple[tuple[float, float], tuple[float, float]]:
    """서로 다른 두 위치를 고른다 (위치가 하나뿐이면 같은 곳)."""
    home = rng.randrange(len(anchors))
    work = rng.randrange(len(anchors) - 1) if len(anchors) > 1 else home
    if len(anchors) > 1 and work >= home:
        work += 1
    return anchors[home], anchors[work]


def generate_personas(
    count: int,
    seed: int,
    start_id: int = DEFAULT_START_ID,
    *,
    anchors: Sequence[tuple[float, float]],
) -> list[Persona]:
    """집·직장은 anchors(실제 활성 음식점의 (경도, 위도), 같은 순서면 같은 결과)에서 뽑는다."""
    if count < 0:
        raise ValueError("count must be >= 0")
    if count and not anchors:
        raise ValueError("anchors must not be empty")
    rng = random.Random(seed)
    personas = []
    for i in range(count):
        home, work = _pick_home_and_work(rng, anchors)
        personas.append(
            Persona(
                user_id=start_id + i,
                category_pref=_category_pref(rng),
                price_tier=rng.randint(1, 3),
                home=home,
                work=work,
                distance_sensitivity=rng.random(),
            )
        )
    return personas
