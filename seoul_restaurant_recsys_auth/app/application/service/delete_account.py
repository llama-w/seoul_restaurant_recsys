"""회원 탈퇴 (spec/features/auth-account-deletion.md)."""

from uuid import uuid4

from app.application.errors import AuthRequiredError
from app.application.port_out.clock import ClockPort
from app.application.port_out.user_deletion_outbox import UserDeletionOutboxPort
from app.application.port_out.user_repository import UserRepositoryPort
from app.domain.user_deletion import UserDeleted


class DeleteAccountService:
    def __init__(
        self,
        users: UserRepositoryPort,
        outbox: UserDeletionOutboxPort,
        clock: ClockPort,
    ):
        self._users = users
        self._outbox = outbox
        self._clock = clock

    async def execute(self, user_id: int, request_id: str | None) -> None:
        if not await self._users.delete(user_id):  # 이미 탈퇴했다
            raise AuthRequiredError
        await self._outbox.add(
            UserDeleted(uuid4(), self._clock.now(), user_id, request_id)
        )
