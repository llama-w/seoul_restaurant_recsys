"""recommend-worker 조립: 설정, 어댑터, Redis Streams 메시지 소스."""

import asyncio
import logging
import time
from collections import deque
from collections.abc import Awaitable, Callable, Mapping
from dataclasses import dataclass, replace
from typing import Any

import psycopg
import redis.asyncio as aioredis
from redis import Redis
from redis.exceptions import ConnectionError as RedisConnectionError
from redis.exceptions import ResponseError
from redis.exceptions import TimeoutError as RedisTimeoutError

from app.adapter.inbound.messaging.consumer import Message, ReviewEventConsumer
from app.adapter.inbound.messaging.user_deleted_consumer import UserDeletedConsumer
from app.adapter.outbound.cache.redis_store import RedisVectorStore
from app.adapter.outbound.persistence.postgres import (
    PgDeletedUsers,
    PgInteractionWriter,
    PgModelParamsReader,
    PgUserHistoryReader,
)
from app.application.port_out.vector_reader import VectorStoreUnavailableError
from app.application.service.apply_review_event import ApplyReviewEventService
from app.application.service.delete_user_data import DeleteUserDataService
from app.core.config import resolve_db_url, resolve_redis_url

log = logging.getLogger(__name__)

STREAM = "place.visit-rating-changed"
USER_DELETED_STREAM = "auth.user-deleted"
GROUP = "recommend-worker"
CONSUMER = "worker-1"
# XREADGROUP 블록 시간과 그보다 긴 소스 연결 소켓 타임아웃
BLOCK_MS = 2_000
SOURCE_SOCKET_TIMEOUT = 10
# XAUTOCLAIM: 다른 소비자 이름의 PEL 에서 이만큼 멈춘 엔트리를 이 주기로 가져온다
CLAIM_MIN_IDLE_MS = 60_000
CLAIM_INTERVAL_SECONDS = 60.0
CLAIM_COUNT = 10
MAX_BACKOFF_SECONDS = 30.0

_TRANSIENT = (
    psycopg.OperationalError,
    VectorStoreUnavailableError,
    RedisConnectionError,
    RedisTimeoutError,
)


def is_transient(error: BaseException) -> bool:
    """DB·Redis 연결 오류/타임아웃: 인프라가 돌아올 때까지 같은 메시지를 재시도한다."""
    return isinstance(error, _TRANSIENT)


@dataclass(frozen=True)
class WorkerSettings:
    db_url: str
    redis_url: str
    consumer: str = CONSUMER
    stream: str = STREAM
    group: str = GROUP
    claim_min_idle_ms: int = CLAIM_MIN_IDLE_MS
    claim_interval_seconds: float = CLAIM_INTERVAL_SECONDS


def worker_settings(env: Mapping[str, str]) -> WorkerSettings:
    return WorkerSettings(
        db_url=resolve_db_url(env),
        redis_url=resolve_redis_url(env),
        consumer=env.get("RC_WORKER_CONSUMER", CONSUMER),
    )


def build_services(
    settings: WorkerSettings,
) -> tuple[ApplyReviewEventService, DeleteUserDataService]:
    store = RedisVectorStore(
        Redis.from_url(settings.redis_url, socket_timeout=5, socket_connect_timeout=5)
    )
    deleted = PgDeletedUsers(settings.db_url)
    apply_review = ApplyReviewEventService(
        interactions=PgInteractionWriter(settings.db_url),
        history=PgUserHistoryReader(settings.db_url),
        current=store,
        items=store,
        params=PgModelParamsReader(settings.db_url),
        vectors=store,
        deleted=deleted,
        deleter=store,
    )
    return apply_review, DeleteUserDataService(deleted, store)


_REDIS_ERRORS = (RedisConnectionError, RedisTimeoutError, OSError)


class RedisStreamMessageSource:
    """소비자 그룹으로 스트림을 읽는 MessageSource (최소 한 번).

    순서: 자기 PEL(직전 실행에서 확인 못 한 엔트리) → 주기적 XAUTOCLAIM(주인 잃은 PEL) → 새 엔트리(`>`).
    Redis 연결 오류는 1, 2, 4 … 최대 30초 백오프로 다시 시도하고 프로세스를 끝내지 않는다.
    """

    def __init__(
        self,
        redis: aioredis.Redis,
        settings: WorkerSettings,
        stop: asyncio.Event,
        *,
        sleep: Callable[[float], Awaitable[Any]] = asyncio.sleep,
        clock: Callable[[], float] = time.monotonic,
    ):
        self._redis = redis
        self._s = settings
        self._stop = stop
        self._sleep = sleep
        self._clock = clock
        self._group_ready = False
        # 자기 PEL 을 다 읽을 때까지 이 ID 뒤부터 읽는다. None 이면 새 엔트리만
        self._pending_cursor: str | None = "0"
        self._next_claim = 0.0
        self._claimed: deque[Message] = deque()

    async def next(self) -> Message | None:
        backoff = 1.0
        while not self._stop.is_set():
            try:
                message = await self._read()
            except _REDIS_ERRORS as e:
                await self._wait_after_error("read", e, backoff)
                backoff = min(backoff * 2, MAX_BACKOFF_SECONDS)
                continue
            if message is not None:
                return message
            backoff = 1.0
        return None

    async def ack(self, message: Message) -> None:
        backoff = 1.0
        while True:
            try:
                await self._redis.xack(self._s.stream, self._s.group, message.stream_id)
                return
            except _REDIS_ERRORS as e:
                if self._stop.is_set():
                    # 확인 못 한 엔트리는 다음 기동 때 자기 PEL 에서 다시 처리된다 (멱등)
                    log.warning(
                        "stopping before ack", extra={"streamId": message.stream_id}
                    )
                    return
                await self._wait_after_error("ack", e, backoff)
                backoff = min(backoff * 2, MAX_BACKOFF_SECONDS)

    async def _read(self) -> Message | None:
        if not self._group_ready:
            await self._ensure_group()
        if self._pending_cursor is not None:
            message = await self._read_one(self._pending_cursor, block=None)
            if message is not None:
                self._pending_cursor = message.stream_id
                return message
            self._pending_cursor = None
        if self._claimed:
            return self._claimed.popleft()
        if self._clock() >= self._next_claim:
            await self._claim()
            self._next_claim = self._clock() + self._s.claim_interval_seconds
            if self._claimed:
                return self._claimed.popleft()
        return await self._read_one(">", block=BLOCK_MS)

    async def _ensure_group(self) -> None:
        try:
            await self._redis.xgroup_create(
                self._s.stream, self._s.group, id="0", mkstream=True
            )
        except ResponseError as e:
            if not str(e).startswith("BUSYGROUP"):
                raise
        self._group_ready = True

    async def _read_one(self, start: str, block: int | None) -> Message | None:
        response = await self._redis.xreadgroup(
            self._s.group,
            self._s.consumer,
            {self._s.stream: start},
            count=1,
            block=block,
        )
        entries = response[0][1] if response else []
        if not entries:
            return None
        entry_id, fields = entries[0]
        return _message(entry_id, fields)

    async def _claim(self) -> None:
        start = "0-0"
        while True:
            # Redis 7: [다음 시작 ID, 가져온 엔트리, 이미 지워진(잘린) ID 목록]
            next_start, entries, deleted = await self._redis.xautoclaim(
                self._s.stream,
                self._s.group,
                self._s.consumer,
                self._s.claim_min_idle_ms,
                start_id=start,
                count=CLAIM_COUNT,
            )
            self._claimed.extend(_message(i, f) for i, f in entries)
            # 지워진 ID 는 Redis 가 PEL 에서 이미 뺐다. 값 없는 메시지로 넘겨 trimmed 로그를 남긴다
            self._claimed.extend(Message(_text(i), None) for i in deleted)
            start = _text(next_start)
            if start == "0-0":
                return

    async def _wait_after_error(
        self, operation: str, error: BaseException, backoff: float
    ) -> None:
        log.warning(
            "review stream unavailable",
            extra={
                "stream": self._s.stream,
                "operation": operation,
                "backoffSeconds": backoff,
                "reason": f"{type(error).__name__}: {error}",
            },
        )
        await self._sleep(backoff)


def _text(value: bytes | str) -> str:
    return value.decode() if isinstance(value, bytes) else value


def _message(entry_id: bytes | str, fields: dict | None) -> Message:
    """값이 없는 엔트리(MAXLEN 으로 잘려 PEL 에만 남은 ID)는 value=None 이다."""
    value = (fields or {}).get(b"payload")
    return Message(_text(entry_id), value)


async def run_worker(settings: WorkerSettings, stop: asyncio.Event) -> None:
    apply_review, delete_user_data = build_services(settings)
    deletion_settings = replace(settings, stream=USER_DELETED_STREAM)
    redis = aioredis.Redis.from_url(
        settings.redis_url,
        socket_timeout=SOURCE_SOCKET_TIMEOUT,
        socket_connect_timeout=5,
    )
    log.info(
        "recommend-worker started: stream=%s group=%s consumer=%s",
        settings.stream,
        settings.group,
        settings.consumer,
    )
    # 두 스트림의 처리는 겹치지 않게 한다: 리뷰의 "탈퇴 확인 → 저장 → 벡터 쓰기" 사이에 탈퇴 삭제가 끼면 벡터가 남는다
    lock = asyncio.Lock()

    async def run_exclusively(function: Callable[..., Any], *args: Any) -> Any:
        async with lock:
            return await asyncio.to_thread(function, *args)

    reviews = ReviewEventConsumer(
        RedisStreamMessageSource(redis, settings, stop),
        apply_review,
        is_transient=is_transient,
        run_sync=run_exclusively,
        should_stop=stop.is_set,
    )
    deletions = UserDeletedConsumer(
        RedisStreamMessageSource(redis, deletion_settings, stop),
        delete_user_data,
        is_transient=is_transient,
        run_sync=run_exclusively,
        should_stop=stop.is_set,
    )
    try:
        # 한쪽이 예외로 끝나면 프로세스도 끝내 컨테이너가 다시 띄운다
        async with asyncio.TaskGroup() as tasks:
            tasks.create_task(reviews.run())
            tasks.create_task(deletions.run())
    finally:
        await redis.aclose()
        log.info("recommend-worker stopped")
