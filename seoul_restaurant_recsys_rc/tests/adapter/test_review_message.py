import json
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID

import pytest

from app.adapter.inbound.messaging.messages import (
    InvalidMessageError,
    parse_visit_rating_changed,
)
from app.domain.review_event import VisitRatingChanged

SCHEMA = (
    Path(__file__).resolve().parents[3]
    / "contracts"
    / "events"
    / "place.visit-rating-changed.json"
)
EXAMPLE = json.loads(SCHEMA.read_text())["examples"][0]


def raw(**overrides) -> bytes:
    value = {**EXAMPLE, **overrides}
    for key in [k for k, v in overrides.items() if v is ...]:
        del value[key]
    return json.dumps(value).encode()


def test_contract_example_parses_to_domain_event():
    event = parse_visit_rating_changed(json.dumps(EXAMPLE).encode())

    assert event == VisitRatingChanged(
        event_id=UUID(EXAMPLE["eventId"]),
        occurred_at=datetime(2026, 12, 25, 3, 12, 45, tzinfo=UTC),
        user_id=42,
        restaurant_id=913,
        rating=4,
        request_id="gw-1",
    )


def test_request_id_is_optional_and_unknown_fields_are_ignored():
    event = parse_visit_rating_changed(raw(requestId=..., extra=1))

    assert event.request_id is None
    assert event.user_id == 42


def test_null_rating_means_no_effective_rating():
    assert parse_visit_rating_changed(raw(rating=None)).rating is None


@pytest.mark.parametrize(
    "value",
    [
        raw(rating=6),
        raw(rating=0),
        raw(rating="5"),
        raw(rating=5.5),
        raw(userId=0),
        raw(rating="4"),
        raw(rating=...),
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
        parse_visit_rating_changed(value)
