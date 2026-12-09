from datetime import UTC, datetime

import numpy as np
import pytest

from app.domain.fold_in import fold_in, user_confidences
from app.domain.signals import InteractionEvent

T = datetime(2026, 11, 16, tzinfo=UTC)


def _y():
    rng = np.random.default_rng(0)
    return rng.normal(size=(5, 3)).astype(np.float32)


def test_fold_in_matches_direct_normal_equation_solution():
    y = _y()
    yty = y.T @ y
    rows, confidences, reg = [1, 3], [3.0, 11.0], 0.1

    got = fold_in(y, yty, rows, confidences, reg)

    a = y.T.astype(np.float64) @ y + reg * np.eye(3)
    b = np.zeros(3)
    for i, c in zip(rows, confidences, strict=True):
        a += (c - 1) * np.outer(y[i], y[i])
        b += c * y[i]
    expected = np.linalg.solve(a, b)
    np.testing.assert_allclose(got, expected, atol=1e-5)
    assert got.dtype == np.float32
    assert got.shape == (3,)


def test_fold_in_requires_pairs():
    y = _y()
    with pytest.raises(ValueError):
        fold_in(y, y.T @ y, [], [], 0.1)


def _event(restaurant_id, event_type="REVIEW", rating=5, user_id=42):
    return InteractionEvent(user_id, restaurant_id, event_type, rating, T)


def test_single_review_5_gives_one_pair_with_strength_9():
    pairs = user_confidences([_event(913, rating=5)], {913: 0}, alpha=10)

    assert pairs == [(0, 1 + 10 * 9)]


def test_reuses_training_bundling_rules():
    events = [
        _event(1, "CLICK", None),
        _event(1, "VISIT", None),
        _event(2, "REVIEW", 1),  # 낮은 평점: 방문 가중치 제외 → r=1
        _event(3, "CLICK", None),
    ]

    pairs = user_confidences(events, {1: 5, 2: 6, 3: 7}, alpha=2)

    assert pairs == [(5, 1 + 2 * 4), (6, 1 + 2 * 1), (7, 1 + 2 * 1)]


def test_restaurants_missing_from_model_are_dropped():
    assert user_confidences([_event(999)], {913: 0}, alpha=10) == []
    assert user_confidences([_event(999), _event(913)], {913: 0}, alpha=10) == [(0, 91)]
