from dataclasses import dataclass
from datetime import datetime
from uuid import UUID


@dataclass(frozen=True)
class UserDeleted:
    """`auth.user-deleted` 이벤트 (계약: contracts/events/auth.user-deleted.json)."""

    event_id: UUID
    occurred_at: datetime
    user_id: int
    request_id: str | None = None
