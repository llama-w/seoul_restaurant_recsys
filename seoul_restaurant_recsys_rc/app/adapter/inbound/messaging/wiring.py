"""recommend-worker 조립: 설정, 어댑터, Kafka 메시지 소스."""

import asyncio
import logging
from collections.abc import Mapping
from dataclasses import dataclass

import psycopg
from aiokafka import AIOKafkaConsumer, ConsumerRebalanceListener, TopicPartition
from redis import Redis
from redis.exceptions import ConnectionError as RedisConnectionError
from redis.exceptions import TimeoutError as RedisTimeoutError

from app.adapter.inbound.messaging.consumer import Message, ReviewEventConsumer
from app.adapter.outbound.cache.redis_store import RedisVectorStore
from app.adapter.outbound.persistence.postgres import (
    PgInteractionWriter,
    PgModelParamsReader,
    PgUserHistoryReader,
)
from app.application.port_out.vector_reader import VectorStoreUnavailableError
from app.application.service.apply_review_event import ApplyReviewEventService
from app.core.config import resolve_db_url, resolve_redis_url

log = logging.getLogger(__name__)

TOPIC = "place.review-created"
GROUP_ID = "recommend-worker"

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
    bootstrap: str
    db_url: str
    redis_url: str
    topic: str = TOPIC
    group_id: str = GROUP_ID


def worker_settings(env: Mapping[str, str]) -> WorkerSettings:
    return WorkerSettings(
        bootstrap=env.get("RC_KAFKA_BOOTSTRAP", "localhost:9094"),
        db_url=resolve_db_url(env),
        redis_url=resolve_redis_url(env),
    )


# 토픽 생성(place 기동) 전에 구독해도 기본 5분이 아니라 10초 안에 메타데이터를 다시 읽어 할당받는다
METADATA_MAX_AGE_MS = 10_000


def consumer_options(settings: WorkerSettings) -> dict:
    return {
        "bootstrap_servers": settings.bootstrap,
        "group_id": settings.group_id,
        "enable_auto_commit": False,
        "auto_offset_reset": "earliest",
        "metadata_max_age_ms": METADATA_MAX_AGE_MS,
    }


def build_service(settings: WorkerSettings) -> ApplyReviewEventService:
    store = RedisVectorStore(
        Redis.from_url(settings.redis_url, socket_timeout=5, socket_connect_timeout=5)
    )
    return ApplyReviewEventService(
        interactions=PgInteractionWriter(settings.db_url),
        history=PgUserHistoryReader(settings.db_url),
        current=store,
        items=store,
        params=PgModelParamsReader(settings.db_url),
        vectors=store,
    )


class _LogAssignment(ConsumerRebalanceListener):
    def __init__(self, group_id: str):
        self._group_id = group_id

    async def on_partitions_revoked(self, revoked):
        log.info("consumer group %s revoked %s", self._group_id, _names(revoked))

    async def on_partitions_assigned(self, assigned):
        log.info("consumer group %s assigned %s", self._group_id, _names(assigned))


def _names(partitions) -> list[str]:
    return sorted(f"{tp.topic}-{tp.partition}" for tp in partitions)


class KafkaMessageSource:
    """aiokafka 컨슈머를 MessageSource 로 감싼다. stop 이 설정되면 다음 메시지를 기다리지 않는다."""

    def __init__(self, consumer: AIOKafkaConsumer, topic: str, stop: asyncio.Event):
        self._consumer = consumer
        self._topic = topic
        self._stop = stop

    async def next(self) -> Message | None:
        if self._stop.is_set():
            return None
        get = asyncio.ensure_future(self._consumer.getone())
        stopped = asyncio.ensure_future(self._stop.wait())
        done, pending = await asyncio.wait(
            {get, stopped}, return_when=asyncio.FIRST_COMPLETED
        )
        for task in pending:
            task.cancel()
        if get not in done:
            return None
        record = get.result()
        return Message(record.partition, record.offset, record.value)

    async def commit(self, message: Message) -> None:
        await self._consumer.commit(
            {TopicPartition(self._topic, message.partition): message.offset + 1}
        )


async def run_worker(settings: WorkerSettings, stop: asyncio.Event) -> None:
    service = build_service(settings)
    consumer = AIOKafkaConsumer(**consumer_options(settings))
    consumer.subscribe([settings.topic], listener=_LogAssignment(settings.group_id))
    await consumer.start()
    log.info(
        "recommend-worker started: topic=%s group=%s bootstrap=%s",
        settings.topic,
        settings.group_id,
        settings.bootstrap,
    )
    try:
        await ReviewEventConsumer(
            KafkaMessageSource(consumer, settings.topic, stop),
            service,
            is_transient=is_transient,
            should_stop=stop.is_set,
        ).run()
    finally:
        await consumer.stop()
        log.info("recommend-worker stopped")
