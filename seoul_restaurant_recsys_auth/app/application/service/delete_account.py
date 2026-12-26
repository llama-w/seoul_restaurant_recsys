"""회원 탈퇴 (spec/features/auth-account-deletion.md). Apple 유저는 지우기 전에 Apple 토큰을 취소한다
(spec/features/auth-apple-login.md)."""

import logging
from uuid import uuid4

from app.application.errors import (
    AppleReauthRequiredError,
    AppleUnavailableError,
    AuthRequiredError,
)
from app.application.port_out.apple_client import AppleClientPort
from app.application.port_out.clock import ClockPort
from app.application.port_out.user_deletion_outbox import UserDeletionOutboxPort
from app.application.port_out.user_identity_repository import (
    UserIdentityRepositoryPort,
)
from app.application.port_out.user_repository import UserRepositoryPort
from app.domain.apple import APPLE_PROVIDER
from app.domain.user_deletion import UserDeleted

logger = logging.getLogger(__name__)


class DeleteAccountService:
    def __init__(
        self,
        users: UserRepositoryPort,
        identities: UserIdentityRepositoryPort,
        apple: AppleClientPort,
        outbox: UserDeletionOutboxPort,
        clock: ClockPort,
    ):
        self._users = users
        self._identities = identities
        self._apple = apple
        self._outbox = outbox
        self._clock = clock

    async def execute(
        self, user_id: int, request_id: str | None, apple_code: str | None = None
    ) -> None:
        if await self._identities.has_provider(user_id, APPLE_PROVIDER):
            await self._revoke_apple(apple_code)
        if not await self._users.delete(user_id):  # 이미 탈퇴했다
            raise AuthRequiredError
        await self._outbox.add(
            UserDeleted(uuid4(), self._clock.now(), user_id, request_id)
        )

    async def _revoke_apple(self, code: str | None) -> None:
        """Apple 장애·설정 없음은 건너뛴다(탈퇴가 막히면 안 된다). code 거절은 그대로 올린다."""
        if not code:
            raise AppleReauthRequiredError
        if not self._apple.configured:
            _warn_revoke_skipped("not-configured")
            return
        try:
            await self._apple.revoke(await self._apple.exchange_code(code))
        except AppleUnavailableError as error:
            _warn_revoke_skipped("unavailable", str(error))


def _warn_revoke_skipped(reason: str, detail: str | None = None) -> None:
    # detail 은 어댑터의 고정 문구(상태 코드·오류 종류)다
    extra = {"reason": reason} | ({"detail": detail} if detail else {})
    logger.warning("apple revoke skipped", extra=extra)
