from sqlalchemy import func, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.outbound.persistence.models import UserDeletionOutboxModel
from app.domain.user_deletion import UserDeleted


class SqlUserDeletionOutboxRepository:
    def __init__(self, session: AsyncSession):
        self._session = session

    async def add(self, event: UserDeleted) -> None:
        self._session.add(
            UserDeletionOutboxModel(
                event_id=event.event_id,
                user_id=event.user_id,
                request_id=event.request_id,
                occurred_at=event.occurred_at,
            )
        )
        await self._session.flush()

    async def lock_unpublished(self, limit: int) -> list[UserDeleted]:
        models = await self._session.scalars(
            select(UserDeletionOutboxModel)
            .where(UserDeletionOutboxModel.published_at.is_(None))
            .order_by(UserDeletionOutboxModel.id)
            .limit(limit)
            .with_for_update(skip_locked=True)
        )
        return [
            UserDeleted(m.event_id, m.occurred_at, m.user_id, m.request_id)
            for m in models
        ]

    async def mark_published(self, events: list[UserDeleted]) -> None:
        await self._session.execute(
            update(UserDeletionOutboxModel)
            .where(UserDeletionOutboxModel.event_id.in_([e.event_id for e in events]))
            .values(published_at=func.now())
        )
