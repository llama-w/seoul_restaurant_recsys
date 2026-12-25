from app.application.port_out.user_deleted_publisher import UserDeletedPublisherPort
from app.application.port_out.user_deletion_outbox import UserDeletionOutboxPort

BATCH = 100


class RelayUserDeletionsService:
    """아웃박스의 탈퇴 이벤트를 발행한다. 도중에 실패하면 표시가 롤백되어 다시 발행된다 (최소 한 번)."""

    def __init__(
        self, outbox: UserDeletionOutboxPort, publisher: UserDeletedPublisherPort
    ):
        self._outbox = outbox
        self._publisher = publisher

    async def execute(self) -> int:
        events = await self._outbox.lock_unpublished(BATCH)
        for event in events:
            await self._publisher.publish(event)
        if events:
            await self._outbox.mark_published(events)
        return len(events)
