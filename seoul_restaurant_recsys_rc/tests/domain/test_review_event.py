from dataclasses import FrozenInstanceError
from datetime import UTC, datetime
from uuid import UUID

import pytest

from app.domain.review_event import VisitRatingChanged


def test_visit_rating_changed_is_immutable_value():
    event = VisitRatingChanged(
        event_id=UUID("5b0c6a2e-8f1d-4c3a-9b7e-2d4f6a8c1e30"),
        occurred_at=datetime(2026, 12, 25, 3, 12, 45, tzinfo=UTC),
        user_id=42,
        restaurant_id=913,
        rating=None,
        request_id="gw-1",
    )

    with pytest.raises(FrozenInstanceError):
        event.rating = 1  # type: ignore[misc]
    assert event.request_id == "gw-1"
