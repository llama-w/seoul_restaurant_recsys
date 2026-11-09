import numpy as np
import pytest

from app.domain.signals import PairSignal
from app.domain.taste import (
    category_affinity,
    history_taste,
    popularity_taste,
    rank_average,
    spearman,
    taste_metrics,
    taste_users,
)

CATS = ["A", "B", "C"]


def test_spearman_same_and_reversed():
    x = np.array([1.0, 2.0, 3.0, 4.0])
    assert spearman(x, x * 10) == pytest.approx(1.0)
    assert spearman(x, -x) == pytest.approx(-1.0)


def test_ties_use_average_rank_and_zero_variance_is_zero():
    assert rank_average(np.array([1.0, 1.0, 3.0])).tolist() == [1.5, 1.5, 3.0]
    assert spearman(np.array([2.0, 2.0, 2.0]), np.array([1.0, 2.0, 3.0])) == 0.0
    assert spearman(np.array([1.0, 2.0, 3.0]), np.array([5.0, 5.0, 5.0])) == 0.0


def test_category_affinity_equals_mean_item_score():
    user = np.array([[1.0, 2.0]], dtype=np.float32)
    items = np.array([[1.0, 0.0], [0.0, 1.0], [2.0, 2.0], [1.0, 1.0]], dtype=np.float32)
    item_cat = np.array([0, 0, 1, 2])  # A: 0,1  B: 2  C: 3
    aff = category_affinity(user, items, item_cat, n_categories=3)
    scores = items @ user[0]
    expected = [scores[:2].mean(), scores[2], scores[3]]
    assert aff.shape == (1, 3)
    assert aff[0].tolist() == pytest.approx(expected)


def test_top1_accuracy_half():
    truth = np.array([[3, 1, 0], [3, 1, 0], [0, 1, 3], [0, 3, 1]], dtype=float)
    rec = np.array([[9, 1, 0], [1, 2, 0], [0, 1, 5], [5, 0, 1]], dtype=float)
    # 유저 0: argmax 0=0 ✓, 유저 1: 1≠0 ✗, 유저 2: 2=2 ✓, 유저 3: 0≠1 ✗
    m = taste_metrics(rec, truth)
    assert m["top1_accuracy"] == 0.5
    assert -1 <= m["spearman_mean"] <= 1


def test_top1_ties_prefer_earlier_category():
    truth = np.array([[1.0, 1.0, 0.0]])
    rec = np.array([[2.0, 2.0, 1.0]])
    assert taste_metrics(rec, truth)["top1_accuracy"] == 1.0


def test_spearman_mean_perfect():
    truth = np.array([[3.0, 2.0, 1.0], [1.0, 2.0, 3.0]])
    assert taste_metrics(truth * 2, truth)["spearman_mean"] == pytest.approx(1.0)


CATEGORY_OF = {1: "A", 2: "A", 3: "B", 4: "C"}


def tp(u, r, visit=False, rating=None):
    return PairSignal(u, r, visit, rating)


def test_popularity_taste_same_for_all_and_is_distribution():
    train = [tp(1, 1), tp(1, 3), tp(2, 2), tp(3, 4)]
    vec = popularity_taste(train, CATEGORY_OF, CATS)
    assert vec.tolist() == pytest.approx([0.5, 0.25, 0.25])
    out = popularity_taste(train, CATEGORY_OF, CATS)
    assert out.tolist() == vec.tolist()


def test_history_taste_sums_strength_and_ignores_other_users():
    train = [tp(1, 1), tp(1, 3, visit=True), tp(2, 4, visit=True)]  # r: 1, 4
    hist = history_taste(train, CATEGORY_OF, CATS)
    assert hist[1].tolist() == pytest.approx([1 / 5, 4 / 5, 0])
    assert hist[2].tolist() == pytest.approx([0, 0, 1])


def test_taste_users_requires_persona_and_vector():
    assert taste_users(model_user_ids=[1, 2, 3, 4], persona_user_ids={2, 4, 9}) == [
        2,
        4,
    ]
