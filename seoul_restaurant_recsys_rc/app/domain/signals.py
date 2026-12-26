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
    id: int = 0  # interaction.id. 같은 시각의 REVIEW 순서를 정한다


@dataclass(frozen=True)
class PairSignal:
    user_id: int
    restaurant_id: int
    has_visit: bool  # VISIT 가 있거나 가장 늦은 REVIEW 에 평점이 있음
    rating: int | None  # 가장 늦은 REVIEW 의 평점


def bundle_pairs(events: list[InteractionEvent]) -> list[PairSignal]:
    """(user, restaurant) 마다 어떤 이벤트가 있는지만 본다. 결과는 (user, restaurant) 정렬.
    REVIEW 는 (occurred_at, id) 가 가장 큰 것만 본다. 그 rating 이 None 이면(일기를 모두 지움) REVIEW 가 없는 것과 같다."""
    visit: set[tuple[int, int]] = set()
    click: set[tuple[int, int]] = set()
    review: dict[tuple[int, int], InteractionEvent] = {}
    for e in events:
        key = (e.user_id, e.restaurant_id)
        if e.event_type == "REVIEW":
            latest = review.get(key)
            if latest is None or (e.occurred_at, e.id) > (
                latest.occurred_at,
                latest.id,
            ):
                review[key] = e
        elif e.event_type == "VISIT":
            visit.add(key)
        else:
            click.add(key)
    ratings = {k: e.rating for k, e in review.items() if e.rating is not None}
    return [
        PairSignal(u, r, (u, r) in visit or (u, r) in ratings, ratings.get((u, r)))
        for (u, r) in sorted(visit | click | ratings.keys())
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
