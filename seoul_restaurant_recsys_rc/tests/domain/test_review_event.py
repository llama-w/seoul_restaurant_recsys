from dataclasses import FrozenInstanceError
from datetime import UTC, datetime
from uuid import UUID

import pytest

from app.domain.review_event import ReviewCreated


def test_review_created_is_immutable_value():
    event = ReviewCreated(
        event_id=UUID("5b0c6a2e-8f1d-4c3a-9b7e-2d4f6a8c1e30"),
        occurred_at=datetime(2026, 11, 16, 3, 12, 45, tzinfo=UTC),
        review_id=17,
        user_id=42,
        restaurant_id=913,
        rating=5,
        request_id="gw-1",
    )

    with pytest.raises(FrozenInstanceError):
        event.rating = 1  # type: ignore[misc]
    assert event.request_id == "gw-1"
