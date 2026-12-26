import asyncio
import json
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator, FormatChecker

from app.adapter.inbound.messaging.consumer import Message
from app.adapter.inbound.messaging.messages import (
    InvalidMessageError,
    parse_user_deleted,
)
from app.adapter.inbound.messaging.user_deleted_consumer import UserDeletedConsumer
from tests.adapter.test_review_consumer import (  # noqa: F401 - 픽스처
    FakeSource,
    TransientError,
    sid,
    worker_logs,
)

SCHEMA = json.loads(
    (
        Path(__file__).resolve().parents[3]
        / "contracts"
        / "events"
        / "auth.user-deleted.json"
    ).read_text()
)
EXAMPLE = SCHEMA["examples"][0]


def message(n: int, user_id: int) -> Message:
    return Message(sid(n), json.dumps({**EXAMPLE, "userId": user_id}).encode())


def run(messages, failures=(), stop_after_sleeps=None):
    calls, sleeps, failures = [], [], list(failures)

    class UseCase:
        def delete(self, user_id):
            calls.append(("delete", user_id))
            failure = failures.pop(0) if failures else None
            if failure:
                raise failure

    async def sleep(seconds):
        sleeps.append(seconds)

    async def direct(fn, *args):
        return fn(*args)

    consumer = UserDeletedConsumer(
        FakeSource(messages, calls),
        UseCase(),
        is_transient=lambda e: isinstance(e, TransientError),
        run_sync=direct,
        sleep=sleep,
        should_stop=lambda: (
            stop_after_sleeps is not None and len(sleeps) >= stop_after_sleeps
        ),
    )
    asyncio.run(consumer.run())
    return calls, sleeps


def test_contract_example_is_valid_and_parsed():
    Draft202012Validator.check_schema(SCHEMA)
    assert Draft202012Validator(SCHEMA, format_checker=FormatChecker()).is_valid(
        EXAMPLE
    )
    event = parse_user_deleted(json.dumps({**EXAMPLE, "future": 1}).encode())
    assert (str(event.event_id), event.user_id, event.request_id) == (
        EXAMPLE["eventId"],
        42,
        "gw-1",
    )


@pytest.mark.parametrize(
    "value", [None, b"", b"nope", json.dumps({**EXAMPLE, "userId": 0}).encode()]
)
def test_invalid_payload_is_rejected(value):
    with pytest.raises(InvalidMessageError):
        parse_user_deleted(value)


def test_deletes_then_acks_and_logs(worker_logs):  # noqa: F811
    calls, _ = run([message(0, 42)])

    assert calls == [("delete", 42), ("ack", sid(0))]
    [line] = worker_logs("user data deleted")
    assert (line["userId"], line["requestId"]) == (42, "gw-1")
    assert isinstance(line["lagMs"], float)


def test_unexpected_error_is_not_acked_and_next_is_processed(worker_logs):  # noqa: F811
    calls, sleeps = run([message(0, 1), message(1, 2)], [ValueError("bug")])

    assert calls == [("delete", 1), ("delete", 2), ("ack", sid(1))]
    assert sleeps == []
    [line] = worker_logs("user deletion failed")
    assert (line["level"], line["userId"]) == ("ERROR", 1)
    assert "ValueError: bug" in line["error"]


def test_transient_error_retries_same_message():
    calls, sleeps = run([message(0, 1)], [TransientError(), TransientError()])

    assert calls == [("delete", 1)] * 3 + [("ack", sid(0))]
    assert sleeps == [1, 2]


def test_stop_during_retry_exits_without_ack():
    calls, _ = run([message(0, 1)], [TransientError()] * 9, stop_after_sleeps=2)

    assert calls == [("delete", 1)] * 2


def test_poison_is_logged_as_error_and_acked(worker_logs):  # noqa: F811
    calls, _ = run([Message(sid(0), b"nope")])

    assert calls == [("ack", sid(0))]
    [line] = worker_logs("user deletion failed")
    assert (line["level"], line["reason"]) == ("ERROR", "poison")
