"""이벤트 → (유저, 음식점) 쌍 → 강도 r → 신뢰도 c."""

from dataclasses import dataclass
from datetime import datetime

ALPHA_DEFAULT = 10

# 가중치 표. model_run.params.weights 에 그대로 기록한다.
WEIGHTS = {
    "click": 1,
    "visit": 3,
    "review_bonus": {"3": 1, "4": 3, "5": 5},
    "low_rating_max": 2,
}


@dataclass(frozen=True)
class InteractionEvent:
    user_id: int
    restaurant_id: int
    event_type: str  # CLICK | VISIT | REVIEW
    rating: int | None
    occurred_at: datetime


@dataclass(frozen=True)
class PairSignal:
    user_id: int
    restaurant_id: int
    has_visit: bool  # VISIT 또는 REVIEW 가 있음
    rating: int | None  # 가장 늦은 REVIEW 의 평점


def bundle_pairs(events: list[InteractionEvent]) -> list[PairSignal]:
    """(user, restaurant) 마다 어떤 이벤트가 있는지만 본다. 결과는 (user, restaurant) 정렬."""
    visit: dict[tuple[int, int], bool] = {}
    review: dict[tuple[int, int], tuple[datetime, int | None]] = {}
    for e in events:
        key = (e.user_id, e.restaurant_id)
        visit.setdefault(key, False)
        if e.event_type in ("VISIT", "REVIEW"):
            visit[key] = True
        if e.event_type == "REVIEW" and (
            key not in review or e.occurred_at > review[key][0]
        ):
            review[key] = (e.occurred_at, e.rating)
    return [
        PairSignal(u, r, visit[(u, r)], review[(u, r)][1] if (u, r) in review else None)
        for (u, r) in sorted(visit)
    ]


def strength(pair: PairSignal) -> int:
    """쌍의 강도 r. CLICK 항은 쌍이 존재하면 항상 1."""
    r = WEIGHTS["click"]
    if pair.rating is not None and pair.rating <= WEIGHTS["low_rating_max"]:
        return r  # 가봤지만 별로: 방문 가중치 제외
    if pair.has_visit:
        r += WEIGHTS["visit"]
    if pair.rating is not None:
        r += WEIGHTS["review_bonus"].get(str(pair.rating), 0)
    return r


def confidence(r: int, alpha: float) -> float:
    return 1 + alpha * r
