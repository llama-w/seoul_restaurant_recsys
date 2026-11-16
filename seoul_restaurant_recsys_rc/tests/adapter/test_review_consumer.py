import asyncio
import json
from pathlib import Path

from app.adapter.inbound.messaging.consumer import Message, ReviewEventConsumer
from app.application.port_in.apply_review_event import ApplyResult

SCHEMA = (
    Path(__file__).resolve().parents[3]
    / "contracts"
    / "events"
    / "place.review-created.json"
)
EXAMPLE = json.loads(SCHEMA.read_text())["examples"][0]


class TransientError(Exception):
    pass


def valid(offset: int, user_id: int = 42) -> Message:
    return Message(0, offset, json.dumps({**EXAMPLE, "userId": user_id}).encode())


class FakeSource:
    def __init__(self, messages, calls):
        self._messages = list(messages)
        self.calls = calls

    async def next(self):
        return self._messages.pop(0) if self._messages else None

    async def commit(self, message):
        self.calls.append(("commit", message.offset))


class FakeUseCase:
    def __init__(self, calls, failures=()):
        self.calls = calls
        self.failures = list(
            failures
        )  # apply 호출마다 순서대로 던질 예외 (None 이면 성공)

    def apply(self, event):
        self.calls.append(("apply", event.user_id))
        if self.failures:
            failure = self.failures.pop(0)
            if failure is not None:
                raise failure
        return ApplyResult(True, [7], 1)


def run(messages, failures=(), stop_after_sleeps=None):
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
        FakeUseCase(calls, failures),
        is_transient=lambda e: isinstance(e, TransientError),
        sleep=fake_sleep,
        run_sync=direct,
        should_stop=should_stop,
    )
    asyncio.run(consumer.run())
    return calls, sleeps


def test_each_message_is_processed_then_committed():
    calls, _ = run([valid(0, 1), valid(1, 2), valid(2, 3)])

    assert calls == [
        ("apply", 1),
        ("commit", 0),
        ("apply", 2),
        ("commit", 1),
        ("apply", 3),
        ("commit", 2),
    ]


def test_unparsable_message_is_committed_without_calling_service():
    calls, _ = run([Message(0, 0, b"not json"), valid(1)])

    assert calls == [("commit", 0), ("apply", 42), ("commit", 1)]


def test_transient_errors_retry_same_message_with_backoff_and_no_commit():
    calls, sleeps = run([valid(0)], failures=[TransientError(), TransientError(), None])

    assert calls == [("apply", 42), ("apply", 42), ("apply", 42), ("commit", 0)]
    assert sleeps == [1, 2]


def test_transient_backoff_is_capped_at_30_seconds():
    failures = [TransientError()] * 7 + [None]
    _, sleeps = run([valid(0)], failures=failures)

    assert sleeps == [1, 2, 4, 8, 16, 30, 30]


def test_unexpected_errors_give_up_after_three_attempts_and_commit():
    calls, sleeps = run(
        [valid(0), valid(1, 7)],
        failures=[ValueError("bug"), ValueError("bug"), ValueError("bug"), None],
    )

    assert calls == [
        ("apply", 42),
        ("apply", 42),
        ("apply", 42),
        ("commit", 0),
        ("apply", 7),
        ("commit", 1),
    ]
    assert sleeps == []


def test_stop_during_infrastructure_retry_exits_without_commit():
    calls, sleeps = run(
        [valid(0), valid(1)], failures=[TransientError()] * 10, stop_after_sleeps=2
    )

    assert calls == [("apply", 42), ("apply", 42)]
    assert sleeps == [1, 2]
