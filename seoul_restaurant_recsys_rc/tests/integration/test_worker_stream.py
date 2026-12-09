"""Redis Streams + Postgres: worker 의 그룹 생성, 자기 PEL, XAUTOCLAIM 회수, 잘린 엔트리, Redis 일시 정지."""

import asyncio
import json
import logging
import time
from dataclasses import replace
from pathlib import Path

import psycopg
import pytest

from app.adapter.inbound.messaging.wiring import (
    WorkerSettings,
    run_worker,
    worker_settings,
)

STREAM = "place.review-created"
GROUP = "recommend-worker"
EXAMPLE = json.loads(
    (
        Path(__file__).resolve().parents[3]
        / "contracts"
        / "events"
        / "place.review-created.json"
    ).read_text()
)["examples"][0]


def _payload(n: int = 0) -> bytes:
    return json.dumps(
        {**EXAMPLE, "eventId": f"00000000-0000-4000-8000-{n:012d}"}
    ).encode()


def _rows(db_url: str) -> int:
    with psycopg.connect(db_url) as conn:
        return conn.execute("SELECT count(*) FROM interaction").fetchone()[0]


def _pending(raw_redis) -> int:
    return raw_redis.xpending(STREAM, GROUP)["pending"]


@pytest.fixture
def settings(rc_tables, raw_redis) -> WorkerSettings:
    kwargs = raw_redis.connection_pool.connection_kwargs
    env = {
        "RC_DB_URL": rc_tables,
        "REDIS_URL": f"redis://{kwargs['host']}:{kwargs['port']}/0",
    }
    return worker_settings(env)


async def _run_until(settings, condition, timeout=30.0, during=None):
    """worker 를 띄우고 condition() 이 참이 될 때까지 기다린 뒤 멈춘다. during 은 대기 중 한 번 실행할 코루틴."""
    stop = asyncio.Event()
    worker = asyncio.create_task(run_worker(settings, stop))
    if during is not None:
        await during(worker)
    deadline = time.monotonic() + timeout
    ok = False
    while time.monotonic() < deadline:
        await asyncio.sleep(0.2)
        if worker.done():
            worker.result()  # 예외를 드러낸다
            break
        if condition():
            ok = True
            break
    stop.set()
    await asyncio.wait_for(worker, timeout=15)
    return ok


def test_without_group_worker_creates_it_and_applies_duplicates_once(
    settings, raw_redis
):
    raw_redis.xadd(STREAM, {"payload": _payload(1)})
    raw_redis.xadd(STREAM, {"payload": _payload(1)})  # 같은 eventId (재전달)

    ok = asyncio.run(
        _run_until(
            settings,
            lambda: (
                raw_redis.xinfo_groups(STREAM)
                and raw_redis.xinfo_groups(STREAM)[0]["entries-read"] == 2
                and _pending(raw_redis) == 0
            ),
        )
    )

    assert ok
    [group] = raw_redis.xinfo_groups(STREAM)
    assert group["name"] == GROUP.encode()
    assert _pending(raw_redis) == 0
    assert _rows(settings.db_url) == 1


def test_existing_group_does_not_fail_startup(settings, raw_redis):
    raw_redis.xgroup_create(STREAM, GROUP, id="0", mkstream=True)
    raw_redis.xadd(STREAM, {"payload": _payload(2)})

    ok = asyncio.run(_run_until(settings, lambda: _rows(settings.db_url) == 1))

    assert ok
    assert _pending(raw_redis) == 0


def test_own_unacked_entry_from_previous_run_is_processed_first(settings, raw_redis):
    raw_redis.xgroup_create(STREAM, GROUP, id="0", mkstream=True)
    raw_redis.xadd(STREAM, {"payload": _payload(3)})
    # 직전 실행의 worker-1 이 읽고 확인하지 못한 채 죽었다
    raw_redis.xreadgroup(GROUP, "worker-1", {STREAM: ">"}, count=1)
    assert _pending(raw_redis) == 1

    ok = asyncio.run(
        _run_until(
            settings,
            lambda: _rows(settings.db_url) == 1 and _pending(raw_redis) == 0,
        )
    )

    assert ok


def test_stale_entry_of_other_consumer_is_claimed_and_acked(settings, raw_redis):
    raw_redis.xgroup_create(STREAM, GROUP, id="0", mkstream=True)
    raw_redis.xadd(STREAM, {"payload": _payload(4)})
    raw_redis.xreadgroup(GROUP, "old", {STREAM: ">"}, count=1)
    time.sleep(0.2)

    ok = asyncio.run(
        _run_until(
            replace(settings, claim_min_idle_ms=100),
            lambda: _rows(settings.db_url) == 1 and _pending(raw_redis) == 0,
        )
    )

    assert ok


def test_trimmed_entry_left_in_pel_is_logged_and_removed(settings, raw_redis, caplog):
    caplog.set_level(logging.INFO)
    raw_redis.xgroup_create(STREAM, GROUP, id="0", mkstream=True)
    trimmed = raw_redis.xadd(STREAM, {"payload": _payload(5)}).decode()
    raw_redis.xreadgroup(GROUP, "old", {STREAM: ">"}, count=1)
    raw_redis.xadd(STREAM, {"payload": _payload(6)})
    raw_redis.xtrim(STREAM, maxlen=1, approximate=False)  # 첫 엔트리를 정확히 잘라낸다
    time.sleep(0.2)

    ok = asyncio.run(
        _run_until(
            replace(settings, claim_min_idle_ms=100),
            lambda: _rows(settings.db_url) == 1 and _pending(raw_redis) == 0,
        )
    )

    assert ok
    skipped = [
        r
        for r in caplog.records
        if r.getMessage() == "review event skipped"
        and getattr(r, "reason", None) == "trimmed"
    ]
    assert [r.streamId for r in skipped] == [trimmed]


def test_worker_survives_redis_pause_and_processes_new_entries(
    settings, raw_redis, redis_container
):
    raw_redis.xadd(STREAM, {"payload": _payload(7)})
    container = redis_container.get_wrapped_container()

    async def pause_then_publish(worker):
        deadline = time.monotonic() + 15
        while _rows(settings.db_url) < 1 and time.monotonic() < deadline:
            await asyncio.sleep(0.2)
        container.pause()
        await asyncio.sleep(3)
        container.unpause()
        assert not worker.done()
        raw_redis.xadd(STREAM, {"payload": _payload(8)})

    ok = asyncio.run(
        _run_until(
            settings,
            lambda: _rows(settings.db_url) == 2 and _pending(raw_redis) == 0,
            timeout=45,
            during=pause_then_publish,
        )
    )

    assert ok


def test_trimmed_entry_in_own_pel_is_logged_and_acked(settings, raw_redis, caplog):
    caplog.set_level(logging.INFO)
    raw_redis.xgroup_create(STREAM, GROUP, id="0", mkstream=True)
    trimmed = raw_redis.xadd(STREAM, {"payload": _payload(9)}).decode()
    raw_redis.xreadgroup(GROUP, "worker-1", {STREAM: ">"}, count=1)
    raw_redis.xadd(STREAM, {"payload": _payload(10)})
    raw_redis.xtrim(STREAM, maxlen=1, approximate=False)

    ok = asyncio.run(
        _run_until(
            settings,
            lambda: _rows(settings.db_url) == 1 and _pending(raw_redis) == 0,
        )
    )

    assert ok
    assert [
        r.streamId for r in caplog.records if getattr(r, "reason", None) == "trimmed"
    ] == [trimmed]
