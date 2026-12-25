from dataclasses import dataclass
from datetime import datetime
from uuid import UUID


@dataclass(frozen=True)
class VisitRatingChanged:
    """`place.visit-rating-changed` 이벤트 (계약: contracts/events/place.visit-rating-changed.json).
    rating 이 None 이면 그 가게의 일기가 모두 지워진 것이다. 형식·범위 검증은 메시지를 읽는 adapter 가 한다."""

    event_id: UUID
    occurred_at: datetime
    user_id: int
    restaurant_id: int
    rating: int | None
    request_id: str | None = None
