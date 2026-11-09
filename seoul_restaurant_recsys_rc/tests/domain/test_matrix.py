import random
from datetime import UTC, datetime

from app.domain.matrix import build_matrix
from app.domain.signals import InteractionEvent, bundle_pairs

T = datetime(2026, 1, 1, tzinfo=UTC)


def events():
    return [
        InteractionEvent(30, 7, "CLICK", None, T),
        InteractionEvent(30, 7, "VISIT", None, T),
        InteractionEvent(10, 9, "CLICK", None, T),
        InteractionEvent(20, 7, "CLICK", None, T),
        InteractionEvent(20, 2, "CLICK", None, T),
    ]


def test_ids_sorted_ascending_and_values_are_confidence():
    m = build_matrix(bundle_pairs(events()), alpha=10)
    assert m.user_ids == [10, 20, 30]
    assert m.restaurant_ids == [2, 7, 9]
    dense = m.matrix.toarray()
    assert dense[2][1] == 41  # user 30, restaurant 7: CLICK+VISIT
    assert dense[0][2] == 11  # user 10, restaurant 9
    assert dense[1][0] == 11


def test_shape_and_nnz_match_pairs():
    pairs = bundle_pairs(events())
    m = build_matrix(pairs, alpha=10)
    assert m.matrix.shape == (3, 3)
    assert m.matrix.nnz == len(pairs)
    assert m.matrix.shape == (len(m.user_ids), len(m.restaurant_ids))


def test_order_independent():
    base = events()
    shuffled = base[:]
    random.Random(1).shuffle(shuffled)
    a = build_matrix(bundle_pairs(base), alpha=10)
    b = build_matrix(bundle_pairs(shuffled), alpha=10)
    assert a.user_ids == b.user_ids
    assert a.restaurant_ids == b.restaurant_ids
    assert (a.matrix != b.matrix).nnz == 0
