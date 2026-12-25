"""탈퇴 이벤트 컨슈머 루프 (spec/features/auth-account-deletion.md).

| 상황 | 처리 |
|---|---|
| 파싱 실패 | ERROR `reason=poison`, 확인, 건너뜀 |
| 연결 오류(is_transient) | 확인하지 않고 같은 메시지를 1, 2, 4 … 최대 30초 백오프로 무한 재시도 |
| 그 외 예외 | ERROR(스택), 확인하지 않고 다음으로. 소스의 XAUTOCLAIM 이 PEL 에서 다시 가져온다 |

리뷰 이벤트와 달리 실패한 이벤트를 버리지 않는다: 버리면 개인정보가 남는다.
"""

import asyncio
import logging
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime
from typing import Any

from app.adapter.inbound.messaging.consumer import (
    MAX_BACKOFF_SECONDS,
    Message,
    MessageSource,
)
from app.adapter.inbound.messaging.messages import (
    InvalidMessageError,
    parse_user_deleted,
)
from app.application.port_in.delete_user_data import DeleteUserDataUseCase
from app.core.logging import REQUEST_ID
from app.domain.user_deletion import UserDeleted

log = logging.getLogger(__name__)


class UserDeletedConsumer:
    def __init__(
        self,
        source: MessageSource,
        use_case: DeleteUserDataUseCase,
        *,
        is_transient: Callable[[BaseException], bool],
        run_sync: Callable[..., Awaitable[Any]],
        should_stop: Callable[[], bool],
        sleep: Callable[[float], Awaitable[Any]] = asyncio.sleep,
    ):
        self._source = source
        self._use_case = use_case
        self._is_transient = is_transient
        self._run_sync = run_sync
        self._should_stop = should_stop
        self._sleep = sleep

    async def run(self) -> None:
        while not self._should_stop():
            message = await self._source.next()
            if message is None:
                return
            await self._handle(message)

    async def _handle(self, message: Message) -> None:
        try:
            event = parse_user_deleted(message.value)
        except InvalidMessageError as e:
            log.error(
                "user deletion failed",
                extra={
                    "reason": "poison",
                    "streamId": message.stream_id,
                    "detail": str(e).splitlines()[0],
                },
            )
            await self._source.ack(message)
            return
        token = REQUEST_ID.set(event.request_id)
        try:
            if await self._delete(event, message):
                await self._source.ack(message)
        finally:
            REQUEST_ID.reset(token)

    async def _delete(self, event: UserDeleted, message: Message) -> bool:
        ids = {"eventId": str(event.event_id), "userId": event.user_id}
        backoff = 1.0
        while not self._should_stop():
            try:
                await self._run_sync(self._use_case.delete, event.user_id)
            except Exception as e:
                if not self._is_transient(e):
                    log.error(
                        "user deletion failed",
                        exc_info=e,
                        extra={
                            **ids,
                            "reason": "error",
                            "streamId": message.stream_id,
                        },
                    )
                    return False
                log.warning(
                    "user deletion retry",
                    extra={**ids, "backoffSeconds": backoff, "reason": str(e)},
                )
                await self._sleep(backoff)
                backoff = min(backoff * 2, MAX_BACKOFF_SECONDS)
                continue
            lag = datetime.now(UTC) - event.occurred_at
            log.info(
                "user data deleted",
                extra={**ids, "lagMs": round(lag.total_seconds() * 1000, 1)},
            )
            return True
        return False
