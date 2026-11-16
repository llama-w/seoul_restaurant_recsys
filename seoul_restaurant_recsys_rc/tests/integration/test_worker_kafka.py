"""Kafka + Postgres + Redis: worker 가 중복 포함 메시지 2개를 소비해 interaction 1행, 오프셋 끝까지 커밋."""

import asyncio
import json
import socket
import time
from pathlib import Path

import psycopg
import pytest
from aiokafka import AIOKafkaConsumer, AIOKafkaProducer, TopicPartition
from aiokafka.admin import AIOKafkaAdminClient, NewTopic
from testcontainers.core.container import DockerContainer
from testcontainers.core.wait_strategies import LogMessageWaitStrategy

from app.adapter.inbound.messaging.wiring import WorkerSettings, run_worker

TOPIC = "place.review-created"
EXAMPLE = json.loads(
    (
        Path(__file__).resolve().parents[3]
        / "contracts"
        / "events"
        / "place.review-created.json"
    ).read_text()
)["examples"][0]


def _free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


@pytest.fixture(scope="module")
def kafka_bootstrap():
    """compose 와 같은 apache/kafka:3.9.0 KRaft 단일 노드. EXTERNAL 을 고정 호스트 포트로 광고한다."""
    port = _free_port()
    container = (
        DockerContainer("apache/kafka:3.9.0")
        .with_bind_ports(9094, port)
        .with_envs(
            KAFKA_NODE_ID="1",
            KAFKA_PROCESS_ROLES="broker,controller",
            CLUSTER_ID="JG8LJS3sTMKBS7B42yfArQ",
            KAFKA_LISTENERS="INTERNAL://:9092,EXTERNAL://:9094,CONTROLLER://:9093",
            KAFKA_ADVERTISED_LISTENERS=f"INTERNAL://localhost:9092,EXTERNAL://localhost:{port}",
            KAFKA_LISTENER_SECURITY_PROTOCOL_MAP="INTERNAL:PLAINTEXT,EXTERNAL:PLAINTEXT,CONTROLLER:PLAINTEXT",
            KAFKA_INTER_BROKER_LISTENER_NAME="INTERNAL",
            KAFKA_CONTROLLER_LISTENER_NAMES="CONTROLLER",
            KAFKA_CONTROLLER_QUORUM_VOTERS="1@localhost:9093",
            KAFKA_OFFSETS_TOPIC_REPLICATION_FACTOR="1",
            KAFKA_TRANSACTION_STATE_LOG_REPLICATION_FACTOR="1",
            KAFKA_TRANSACTION_STATE_LOG_MIN_ISR="1",
            KAFKA_GROUP_INITIAL_REBALANCE_DELAY_MS="0",
            KAFKA_AUTO_CREATE_TOPICS_ENABLE="false",
        )
        .waiting_for(
            LogMessageWaitStrategy("Kafka Server started").with_startup_timeout(120)
        )
    )
    with container:
        yield f"localhost:{port}"


async def _prepare(bootstrap: str) -> None:
    admin = AIOKafkaAdminClient(bootstrap_servers=bootstrap)
    await admin.start()
    try:
        await admin.create_topics(
            [NewTopic(TOPIC, num_partitions=3, replication_factor=1)]
        )
    finally:
        await admin.close()
    producer = AIOKafkaProducer(bootstrap_servers=bootstrap)
    await producer.start()
    try:
        value = json.dumps(EXAMPLE).encode()
        key = str(EXAMPLE["userId"]).encode()
        await producer.send_and_wait(TOPIC, value, key=key)
        await producer.send_and_wait(TOPIC, value, key=key)  # 같은 eventId (재전달)
    finally:
        await producer.stop()


async def _lag(bootstrap: str, group: str) -> int:
    """그룹이 커밋한 오프셋과 파티션 끝 오프셋의 차이 합."""
    admin = AIOKafkaAdminClient(bootstrap_servers=bootstrap)
    await admin.start()
    try:
        committed = await admin.list_consumer_group_offsets(group)
    finally:
        await admin.close()
    probe = AIOKafkaConsumer(bootstrap_servers=bootstrap)
    await probe.start()
    try:
        tps = [TopicPartition(TOPIC, p) for p in range(3)]
        ends = await probe.end_offsets(tps)
    finally:
        await probe.stop()
    return sum(
        ends[tp] - (committed[tp].offset if tp in committed else 0) for tp in tps
    )


def _rows(db_url: str) -> int:
    with psycopg.connect(db_url) as conn:
        return conn.execute(
            "SELECT count(*) FROM interaction WHERE event_id = %s",
            (EXAMPLE["eventId"],),
        ).fetchone()[0]


def test_worker_consumes_duplicate_messages_into_one_row_and_commits(
    kafka_bootstrap, rc_tables, raw_redis
):
    kwargs = raw_redis.connection_pool.connection_kwargs
    redis_url = f"redis://{kwargs['host']}:{kwargs['port']}/0"
    settings = WorkerSettings(
        bootstrap=kafka_bootstrap,
        db_url=rc_tables,
        redis_url=redis_url,
        group_id="recommend-worker-it",
    )

    async def scenario() -> int:
        await _prepare(kafka_bootstrap)
        stop = asyncio.Event()
        worker = asyncio.create_task(run_worker(settings, stop))
        deadline = time.monotonic() + 60
        lag = None
        while time.monotonic() < deadline:
            await asyncio.sleep(0.5)
            if worker.done():
                worker.result()  # 예외를 드러낸다
            lag = await _lag(kafka_bootstrap, settings.group_id)
            if lag == 0:
                break
        stop.set()
        await asyncio.wait_for(worker, timeout=30)
        return lag

    lag = asyncio.run(scenario())

    assert lag == 0
    assert _rows(rc_tables) == 1
