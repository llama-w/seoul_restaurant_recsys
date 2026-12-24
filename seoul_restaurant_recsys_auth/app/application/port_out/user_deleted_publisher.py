from typing import Protocol

from app.domain.user_deletion import UserDeleted


class UserDeletedPublisherPort(Protocol):
    async def publish(self, event: UserDeleted) -> None:
        """실패하면 예외를 던진다. 부른 쪽이 나중에 다시 보낸다."""
        ...
