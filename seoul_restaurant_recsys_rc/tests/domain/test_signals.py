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


def ev(user, rest, kind, rating=None, at=T):
    return InteractionEvent(user, rest, kind, rating, at)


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


def test_pairs_split_by_user_and_restaurant():
    pairs = bundle_pairs([ev(1, 1, "CLICK"), ev(1, 2, "CLICK"), ev(2, 1, "CLICK")])
    assert {(p.user_id, p.restaurant_id) for p in pairs} == {(1, 1), (1, 2), (2, 1)}


def test_confidence_is_1_plus_alpha_times_r():
    assert ALPHA_DEFAULT == 10
    assert confidence(4, 10) == 41
    assert confidence(1, 10) == 11
    assert confidence(9, 10) == 91
