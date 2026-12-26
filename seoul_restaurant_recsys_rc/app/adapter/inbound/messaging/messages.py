"""스트림 메시지 파싱 (계약: contracts/events/place.visit-rating-changed.json, auth.user-deleted.json)."""

from typing import Annotated
from uuid import UUID

from pydantic import (
    AwareDatetime,
    BaseModel,
    ConfigDict,
    Field,
    StrictInt,
    StrictStr,
    ValidationError,
)

from app.domain.review_event import VisitRatingChanged
from app.domain.user_deletion import UserDeleted

PositiveId = Annotated[StrictInt, Field(ge=1)]


class InvalidMessageError(Exception):
    pass


class VisitRatingChangedMessage(BaseModel):
    # strict: "5" 같은 문자열 숫자, 정수 타임스탬프, 시간대 없는 시각을 받지 않는다.
    # 모르는 필드는 무시한다 (하위 호환 규칙: 필드 추가만)
    model_config = ConfigDict(strict=True, extra="ignore")

    eventId: UUID
    occurredAt: AwareDatetime
    userId: PositiveId
    restaurantId: PositiveId
    rating: Annotated[StrictInt, Field(ge=1, le=5)] | None  # 필수. null 은 삭제
    requestId: StrictStr | None = None


def parse_visit_rating_changed(value: bytes | None) -> VisitRatingChanged:
    if not value:
        raise InvalidMessageError("empty message")
    try:
        m = VisitRatingChangedMessage.model_validate_json(value)
    except ValidationError as e:
        raise InvalidMessageError(str(e)) from e
    return VisitRatingChanged(
        event_id=m.eventId,
        occurred_at=m.occurredAt,
        user_id=m.userId,
        restaurant_id=m.restaurantId,
        rating=m.rating,
        request_id=m.requestId,
    )


class UserDeletedMessage(BaseModel):
    model_config = ConfigDict(strict=True, extra="ignore")

    eventId: UUID
    occurredAt: AwareDatetime
    userId: PositiveId
    requestId: StrictStr | None = None


def parse_user_deleted(value: bytes | None) -> UserDeleted:
    if not value:
        raise InvalidMessageError("empty message")
    try:
        m = UserDeletedMessage.model_validate_json(value)
    except ValidationError as e:
        raise InvalidMessageError(str(e)) from e
    return UserDeleted(m.eventId, m.occurredAt, m.userId, m.requestId)
