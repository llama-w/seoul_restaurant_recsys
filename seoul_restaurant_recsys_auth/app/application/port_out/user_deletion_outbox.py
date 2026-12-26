from typing import Protocol

from app.domain.user_deletion import UserDeleted


class UserDeletionOutboxPort(Protocol):
    async def add(self, event: UserDeleted) -> None:
        """계정 삭제와 같은 트랜잭션에서 부른다."""
        ...

    async def lock_unpublished(self, limit: int) -> list[UserDeleted]:
        """아직 발행하지 않은 이벤트를 오래된 순으로 잠가서 준다. 다른 릴레이가 잠근 행은 건너뛴다."""
        ...

    async def mark_published(self, events: list[UserDeleted]) -> None: ...
