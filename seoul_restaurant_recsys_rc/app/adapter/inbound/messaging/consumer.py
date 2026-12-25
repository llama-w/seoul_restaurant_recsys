"""리뷰 이벤트 컨슈머 루프: 메시지 하나씩 처리 → 확인(ack) (최소 한 번).

| 상황 | 처리 |
|---|---|
| 값 없음(MAXLEN 으로 잘린 엔트리) | WARN `reason=trimmed`, 확인, 건너뜀 (복구 불가) |
| 파싱 실패 | WARN `reason=poison`, 확인, 건너뜀 (독약 메시지가 스트림을 막지 않게) |
| 탈퇴한 유저 | INFO `reason=deleted-user`, 확인. 저장하지 않는다 |
| 연결 오류(is_transient) | 확인하지 않고 같은 메시지를 1, 2, 4 … 최대 30초 백오프로 무한 재시도 |
| 그 외 예외 | 3회 시도 후 WARN(스택), 확인, 건너뜀 |
"""

import asyncio
import logging
import time
from collections.abc import Awaitable, Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any, Protocol

from app.adapter.inbound.messaging.messages import (
    InvalidMessageError,
    parse_visit_rating_changed,
)
from app.application.port_in.apply_review_event import ApplyReviewEventUseCase
from app.core.logging import REQUEST_ID
from app.domain.review_event import VisitRatingChanged

log = logging.getLogger(__name__)

MAX_UNEXPECTED_ATTEMPTS = 3
MAX_BACKOFF_SECONDS = 30.0


@dataclass(frozen=True)
class Message:
    stream_id: str
    # None: 엔트리가 MAXLEN 으로 잘려 값이 없다 (PEL 에만 ID 가 남은 경우)
    value: bytes | None


class MessageSource(Protocol):
    async def next(self) -> Message | None:
        """다음 메시지. 멈춰야 하면 None."""
        ...

    async def ack(self, message: Message) -> None:
        """이 메시지를 처리했다고 확인한다."""
        ...


class ReviewEventConsumer:
    def __init__(
        self,
        source: MessageSource,
        use_case: ApplyReviewEventUseCase,
        *,
        is_transient: Callable[[BaseException], bool],
        sleep: Callable[[float], Awaitable[Any]] = asyncio.sleep,
        run_sync: Callable[..., Awaitable[Any]] = asyncio.to_thread,
        should_stop: Callable[[], bool] = lambda: False,
    ):
        self._source = source
        self._use_case = use_case
        self._is_transient = is_transient
        self._sleep = sleep
        # DB/Redis 어댑터는 동기라 스레드에서 돌려 이벤트 루프(하트비트)를 막지 않는다
        self._run_sync = run_sync
        # 종료 요청: 인프라 재시도 중이면 확인하지 않고 빠진다 (다음 기동 때 자기 PEL 에서 다시)
        self._should_stop = should_stop

    async def run(self) -> None:
        while not self._should_stop():
            message = await self._source.next()
            if message is None:
                return
            await self.handle(message)

    async def handle(self, message: Message) -> None:
        if message.value is None:
            log.warning(
                "review event skipped",
                extra={"reason": "trimmed", "streamId": message.stream_id},
            )
            await self._source.ack(message)
            return
        try:
            event = parse_visit_rating_changed(message.value)
        except InvalidMessageError as e:
            log.warning(
                "review event skipped",
                extra={
                    "reason": "poison",
                    "streamId": message.stream_id,
                    "detail": str(e).splitlines()[0],
                    "raw": (message.value or b"")[:200].decode("utf-8", "replace"),
                },
            )
            await self._source.ack(message)
            return

        # 이 이벤트를 처리하는 동안의 로그(스레드에서 도는 서비스 포함)에 발행 요청의 requestId 를 싣는다
        token = REQUEST_ID.set(event.request_id)
        try:
            await self._handle_event(message, event)
        finally:
            REQUEST_ID.reset(token)

    async def _handle_event(self, message: Message, event: VisitRatingChanged) -> None:
        ids = {
            "eventId": str(event.event_id),
            "streamId": message.stream_id,
        }
        backoff = 1.0
        unexpected = 0
        while True:
            started = time.monotonic()
            try:
                result = await self._run_sync(self._use_case.apply, event)
                break
            except Exception as e:
                if self._is_transient(e):
                    if self._should_stop():
                        log.warning("stopping during retry; not acked", extra=ids)
                        return
                    log.warning(
                        "review event retry",
                        extra={**ids, "backoffSeconds": backoff, "reason": str(e)},
                    )
                    await self._sleep(backoff)
                    backoff = min(backoff * 2, MAX_BACKOFF_SECONDS)
                    if self._should_stop():
                        log.warning("stopping during retry; not acked", extra=ids)
                        return
                    continue
                unexpected += 1
                if unexpected >= MAX_UNEXPECTED_ATTEMPTS:
                    log.warning(
                        "review event skipped",
                        exc_info=e,
                        extra={**ids, "reason": "error", "attempts": unexpected},
                    )
                    await self._source.ack(message)
                    return
        await self._source.ack(message)
        fields = {
            "eventId": str(event.event_id),
            "userId": event.user_id,
            "inserted": result.inserted,
        }
        if result.deleted_user:
            log.info(
                "review event skipped",
                extra={
                    **fields,
                    "reason": "deleted-user",
                    "streamId": message.stream_id,
                },
            )
            return
        if not result.model:
            # 학습 전이거나 서빙 모델의 파라미터가 없다: 저장만 했고 다음 학습이 이 행을 포함한다
            log.warning(
                "review event skipped",
                extra={
                    **fields,
                    "reason": "no-model",
                    "streamId": message.stream_id,
                },
            )
            return
        applied = {
            **fields,
            "pairs": result.pairs,
            "durationMs": round((time.monotonic() - started) * 1000, 1),
            "lagMs": round(
                (datetime.now(UTC) - event.occurred_at).total_seconds() * 1000, 1
            ),
        }
        if result.runs:
            # 로그 값은 스칼라만 (배열 금지). 처리 도중 학습이 전환돼 run 두 개에 썼다면
            # 마지막 것이 지금 서빙 중인 run 이다
            applied["runId"] = result.runs[-1]
        log.info("review event applied", extra=applied)
