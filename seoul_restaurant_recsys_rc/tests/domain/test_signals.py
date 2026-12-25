from datetime import UTC, datetime

import pytest

from app.domain.signals import (
    ALPHA_DEFAULT,
    InteractionEvent,
    bundle_pairs,
    confidence,
    strength,
)

T = datetime(2026, 1, 1, tzinfo=UTC)


def ev(user, rest, kind, rating=None, at=T, id=0):
    return InteractionEvent(user, rest, kind, rating, at, id)


def one_pair(events):
    pairs = bundle_pairs(events)
    assert len(pairs) == 1
    return pairs[0]


def test_click_only_strength_1():
    assert strength(one_pair([ev(1, 1, "CLICK")])) == 1


def test_click_visit_strength_4():
    assert strength(one_pair([ev(1, 1, "CLICK"), ev(1, 1, "VISIT")])) == 4


@pytest.mark.parametrize("rating,expected", [(3, 5), (4, 7), (5, 9)])
def test_review_bonus(rating, expected):
    pair = one_pair([ev(1, 1, "CLICK"), ev(1, 1, "VISIT"), ev(1, 1, "REVIEW", rating)])
    assert strength(pair) == expected


@pytest.mark.parametrize("rating", [1, 2])
def test_low_rating_drops_visit_weight(rating):
    pair = one_pair([ev(1, 1, "CLICK"), ev(1, 1, "VISIT"), ev(1, 1, "REVIEW", rating)])
    assert strength(pair) == 1


def test_visit_without_click_strength_4():
    assert strength(one_pair([ev(1, 1, "VISIT")])) == 4


def test_review_without_click_or_visit_counts_visit_weight():
    assert strength(one_pair([ev(1, 1, "REVIEW", 4)])) == 7


def test_duplicate_clicks_make_one_pair_with_strength_1():
    pair = one_pair([ev(1, 1, "CLICK")] * 3)
    assert strength(pair) == 1


def test_latest_review_rating_wins():
    early = datetime(2026, 1, 1, tzinfo=UTC)
    late = datetime(2026, 2, 1, tzinfo=UTC)
    pair = one_pair([ev(1, 1, "REVIEW", 1, late), ev(1, 1, "REVIEW", 5, early)])
    assert pair.rating == 1
    assert strength(pair) == 1


LATER = datetime(2026, 2, 1, tzinfo=UTC)


@pytest.mark.parametrize("order", [1, -1])
def test_latest_review_by_time_then_id_wins(order):
    events = [ev(1, 1, "REVIEW", 5, id=10), ev(1, 1, "REVIEW", 3, id=11)]

    assert one_pair(events[::order]).rating == 3


def test_rating_5_then_2_counts_as_2():
    pair = one_pair([ev(1, 1, "REVIEW", 5, id=1), ev(1, 1, "REVIEW", 2, LATER, 2)])

    assert pair.rating == 2
    assert strength(pair) == 1


def test_null_latest_review_removes_the_pair():
    events = [ev(1, 1, "REVIEW", 5, id=1), ev(1, 1, "REVIEW", None, LATER, 2)]

    assert bundle_pairs(events) == []


def test_review_after_null_review_counts_again():
    events = [ev(1, 1, "REVIEW", None, id=1), ev(1, 1, "REVIEW", 4, LATER, 2)]

    assert strength(one_pair(events)) == 7


@pytest.mark.parametrize("kind,expected", [("CLICK", 1), ("VISIT", 4)])
def test_null_latest_review_keeps_click_and_visit(kind, expected):
    pair = one_pair(
        [
            ev(1, 1, kind),
            ev(1, 1, "REVIEW", 5, id=1),
            ev(1, 1, "REVIEW", None, LATER, 2),
        ]
    )

    assert pair.rating is None
    assert strength(pair) == expected


def test_pairs_split_by_user_and_restaurant():
    pairs = bundle_pairs([ev(1, 1, "CLICK"), ev(1, 2, "CLICK"), ev(2, 1, "CLICK")])
    assert {(p.user_id, p.restaurant_id) for p in pairs} == {(1, 1), (1, 2), (2, 1)}


def test_confidence_is_1_plus_alpha_times_r():
    assert ALPHA_DEFAULT == 10
    assert confidence(4, 10) == 41
    assert confidence(1, 10) == 11
    assert confidence(9, 10) == 91
