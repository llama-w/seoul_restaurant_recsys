import asyncio
import json
import logging
from datetime import UTC, datetime, timedelta
from pathlib import Path

import pytest

from app.adapter.inbound.messaging.consumer import Message, ReviewEventConsumer
from app.application.port_in.apply_review_event import ApplyResult
from app.core.logging import JsonFormatter

SCHEMA = (
    Path(__file__).resolve().parents[3]
    / "contracts"
    / "events"
    / "place.visit-rating-changed.json"
)
EXAMPLE = json.loads(SCHEMA.read_text())["examples"][0]


class TransientError(Exception):
    pass


def sid(n: int) -> str:
    return f"1765250000000-{n}"


def valid(n: int, user_id: int = 42) -> Message:
    return Message(sid(n), json.dumps({**EXAMPLE, "userId": user_id}).encode())


class FakeSource:
    def __init__(self, messages, calls):
        self._messages = list(messages)
        self.calls = calls

    async def next(self):
        return self._messages.pop(0) if self._messages else None

    async def ack(self, message):
        self.calls.append(("ack", message.stream_id))


class FakeUseCase:
    def __init__(self, calls, failures=(), results=()):
        self.calls = calls
        # apply 호출마다 순서대로 던질 예외 (None 이면 성공)
        self.failures = list(failures)
        self.results = list(results)

    def apply(self, event):
        self.calls.append(("apply", event.user_id))
        if self.failures:
            failure = self.failures.pop(0)
            if failure is not None:
                raise failure
        return self.results.pop(0) if self.results else ApplyResult(True, [7], 1)


def run(messages, failures=(), stop_after_sleeps=None, results=()):
    calls: list[tuple] = []
    sleeps: list[float] = []

    async def fake_sleep(seconds):
        sleeps.append(seconds)

    def should_stop():
        return stop_after_sleeps is not None and len(sleeps) >= stop_after_sleeps

    async def direct(fn, *args):
        return fn(*args)

    consumer = ReviewEventConsumer(
        FakeSource(messages, calls),
        FakeUseCase(calls, failures, results),
        is_transient=lambda e: isinstance(e, TransientError),
        sleep=fake_sleep,
        run_sync=direct,
        should_stop=should_stop,
    )
    asyncio.run(consumer.run())
    return calls, sleeps


def test_each_message_is_processed_then_acked():
    calls, _ = run([valid(0, 1), valid(1, 2), valid(2, 3)])

    assert calls == [
        ("apply", 1),
        ("ack", sid(0)),
        ("apply", 2),
        ("ack", sid(1)),
        ("apply", 3),
        ("ack", sid(2)),
    ]


def test_unparsable_message_is_acked_without_calling_service():
    calls, _ = run([Message(sid(0), b"not json"), valid(1)])

    assert calls == [("ack", sid(0)), ("apply", 42), ("ack", sid(1))]


def test_trimmed_message_without_value_is_acked_without_calling_service():
    calls, _ = run([Message(sid(0), None), valid(1)])

    assert calls == [("ack", sid(0)), ("apply", 42), ("ack", sid(1))]


def test_transient_errors_retry_same_message_with_backoff_and_no_ack():
    calls, sleeps = run([valid(0)], failures=[TransientError(), TransientError(), None])

    assert calls == [("apply", 42), ("apply", 42), ("apply", 42), ("ack", sid(0))]
    assert sleeps == [1, 2]


def test_transient_backoff_is_capped_at_30_seconds():
    failures = [TransientError()] * 7 + [None]
    _, sleeps = run([valid(0)], failures=failures)

    assert sleeps == [1, 2, 4, 8, 16, 30, 30]


def test_unexpected_errors_give_up_after_three_attempts_and_ack():
    calls, sleeps = run(
        [valid(0), valid(1, 7)],
        failures=[ValueError("bug"), ValueError("bug"), ValueError("bug"), None],
    )

    assert calls == [
        ("apply", 42),
        ("apply", 42),
        ("apply", 42),
        ("ack", sid(0)),
        ("apply", 7),
        ("ack", sid(1)),
    ]
    assert sleeps == []


def test_stop_during_infrastructure_retry_exits_without_ack():
    calls, sleeps = run(
        [valid(0), valid(1)], failures=[TransientError()] * 10, stop_after_sleeps=2
    )

    assert calls == [("apply", 42), ("apply", 42)]
    assert sleeps == [1, 2]


@pytest.fixture
def worker_logs(caplog):
    caplog.set_level(logging.DEBUG)
    caplog.handler.setFormatter(JsonFormatter("recommend-worker"))

    def lines(message=None) -> list[dict]:
        out = [json.loads(line) for line in caplog.text.splitlines() if line]
        return [x for x in out if message is None or x["message"] == message]

    return lines


def event_message(offset, request_id=..., occurred_at=None):
    body = {**EXAMPLE, "eventId": f"00000000-0000-4000-8000-{offset:012d}"}
    if occurred_at is not None:
        body["occurredAt"] = occurred_at
    if request_id is ...:
        pass
    elif request_id is None:
        body.pop("requestId", None)
    else:
        body["requestId"] = request_id
    return Message(sid(offset), json.dumps(body).encode())


def test_applied_log_has_fixed_message_and_fields(worker_logs):
    occurred = (datetime.now(UTC) - timedelta(seconds=2)).isoformat()
    run([event_message(0, "r-3", occurred)])

    [line] = worker_logs("review event applied")
    assert line["level"] == "INFO"
    assert line["service"] == "recommend-worker"
    assert line["requestId"] == "r-3"
    assert line["eventId"] == "00000000-0000-4000-8000-000000000000"
    assert line["userId"] == 42
    assert line["inserted"] is True
    assert line["pairs"] == 1
    assert isinstance(line["durationMs"], float)
    assert line["lagMs"] >= 2000


def test_request_id_does_not_leak_to_next_event(worker_logs):
    run([event_message(0, "r-3"), event_message(1, None)])

    first, second = worker_logs("review event applied")
    assert first["requestId"] == "r-3"
    assert "requestId" not in second


def test_poison_message_logs_skipped_with_reason_and_stream_id(worker_logs):
    run([Message("1765250000000-41", b"not json")])

    [line] = worker_logs("review event skipped")
    assert line["level"] == "WARN"
    assert line["reason"] == "poison"
    assert line["streamId"] == "1765250000000-41"
    assert "partition" not in line
    assert "offset" not in line
    assert "eventId" not in line


def test_trimmed_message_logs_skipped_reason_trimmed(worker_logs):
    run([Message("1765250000000-7", None)])

    [line] = worker_logs("review event skipped")
    assert line["level"] == "WARN"
    assert line["reason"] == "trimmed"
    assert line["streamId"] == "1765250000000-7"
    assert "partition" not in line


def test_retry_and_error_logs_carry_stream_id(worker_logs):
    run(
        [event_message(3, "r-8")],
        failures=[TransientError(), ValueError("bug")] + [ValueError("bug")] * 2,
    )

    [retry] = worker_logs("review event retry")
    [skipped] = worker_logs("review event skipped")
    assert retry["streamId"] == sid(3)
    assert skipped["streamId"] == sid(3)
    assert "offset" not in retry and "offset" not in skipped


def test_unexpected_errors_log_skipped_reason_error_with_stack(worker_logs):
    run([event_message(0, "r-9")], failures=[ValueError("bug")] * 3)

    [line] = worker_logs("review event skipped")
    assert line["reason"] == "error"
    assert line["eventId"] == "00000000-0000-4000-8000-000000000000"
    assert line["requestId"] == "r-9"
    assert "ValueError: bug" in line["error"]


def test_no_model_logs_skipped_reason_no_model(worker_logs):
    run([event_message(0, "r-4")], results=[ApplyResult(True, [], 0, model=False)])

    [line] = worker_logs("review event skipped")
    assert line["reason"] == "no-model"
    assert line["requestId"] == "r-4"
    assert line["inserted"] is True
    assert worker_logs("review event applied") == []


def _all_values_scalar(line: dict) -> bool:
    return all(isinstance(v, str | int | float | bool) for v in line.values())


def test_worker_log_values_are_scalars_and_run_id_is_last_run(worker_logs):
    run(
        [
            event_message(0, "r-5"),
            Message(sid(1), b"not json"),
            event_message(2, "r-6"),
        ],
        results=[ApplyResult(True, [7, 8], 1), ApplyResult(True, [], 0, model=False)],
    )

    lines = worker_logs()
    assert lines
    assert all(_all_values_scalar(x) for x in lines), lines
    [applied] = worker_logs("review event applied")
    assert applied["runId"] == 8  # 처리 도중 전환됐으면 마지막(지금 서빙 중인) run
    assert "runs" not in applied


def test_applied_without_written_run_has_no_run_id(worker_logs):
    run([event_message(0, "r-7")], results=[ApplyResult(True, [], 0)])

    [applied] = worker_logs("review event applied")
    assert "runId" not in applied
    assert applied["pairs"] == 0
