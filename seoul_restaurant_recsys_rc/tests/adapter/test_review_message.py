import json
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID

import pytest

from app.adapter.inbound.messaging.messages import (
    InvalidMessageError,
    parse_review_created,
)
from app.domain.review_event import ReviewCreated

SCHEMA = (
    Path(__file__).resolve().parents[3]
    / "contracts"
    / "events"
    / "place.review-created.json"
)
EXAMPLE = json.loads(SCHEMA.read_text())["examples"][0]


def raw(**overrides) -> bytes:
    value = {**EXAMPLE, **overrides}
    for key in [k for k, v in overrides.items() if v is ...]:
        del value[key]
    return json.dumps(value).encode()


def test_contract_example_parses_to_domain_event():
    event = parse_review_created(json.dumps(EXAMPLE).encode())

    assert event == ReviewCreated(
        event_id=UUID(EXAMPLE["eventId"]),
        occurred_at=datetime(2026, 11, 16, 3, 12, 45, tzinfo=UTC),
        review_id=17,
        user_id=42,
        restaurant_id=913,
        rating=5,
        request_id="gw-1",
    )


def test_request_id_is_optional_and_unknown_fields_are_ignored():
    event = parse_review_created(raw(requestId=..., extra=1))

    assert event.request_id is None
    assert event.user_id == 42


@pytest.mark.parametrize(
    "value",
    [
        raw(rating=6),
        raw(rating=0),
        raw(rating="5"),
        raw(rating=5.5),
        raw(userId=0),
        raw(reviewId=0),
        raw(restaurantId=-1),
        raw(eventId=...),
        raw(eventId="not-a-uuid"),
        raw(occurredAt="not-a-date"),
        raw(occurredAt=1763262765),
        raw(occurredAt="2026-11-16T03:12:45"),  # 시간대 없음
        b"not json",
        b"[]",
        b"",
        None,
    ],
)
def test_invalid_messages_raise_parse_error(value):
    with pytest.raises(InvalidMessageError):
        parse_review_created(value)
