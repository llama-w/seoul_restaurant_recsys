from dataclasses import dataclass
from datetime import datetime
from uuid import UUID


@dataclass(frozen=True)
class ReviewCreated:
    """`place.review-created` 이벤트 (계약: contracts/events/place.review-created.json).
    형식·범위 검증은 메시지를 읽는 adapter 가 한다."""

    event_id: UUID
    occurred_at: datetime
    review_id: int
    user_id: int
    restaurant_id: int
    rating: int
    request_id: str | None = None
