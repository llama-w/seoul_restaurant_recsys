import numpy as np

from app.domain.rank_stable import rank_stable, score_items
from app.domain.vectors import encode_vector

NEG_INF = float("-inf")


def test_sorted_by_score_descending():
    assert rank_stable([10, 20, 30], [1.0, 3.0, 2.0]) == [20, 30, 10]


def test_ties_keep_input_order_not_id_order():
    assert rank_stable([30, 10, 20], [1.0, 1.0, 1.0]) == [30, 10, 20]


def test_neg_inf_at_bottom_in_input_order():
    ranked = rank_stable([5, 1, 9, 3], [NEG_INF, 2.0, NEG_INF, 2.0])
    assert ranked == [1, 3, 5, 9]
    assert rank_stable([9, 5, 1], [NEG_INF, NEG_INF, 0.5]) == [1, 9, 5]


def test_empty():
    assert rank_stable([], []) == []


def test_scores_are_dot_products_with_float32_decoding():
    rng = np.random.default_rng(0)
    user = rng.random(8, dtype=np.float32)
    items = rng.random((3, 8), dtype=np.float32)
    raw = [encode_vector(items[0]), None, encode_vector(items[2])]
    scores = score_items(encode_vector(user), raw)
    assert scores[0] == np.float64(items[0] @ user) or np.isclose(
        scores[0], items[0] @ user
    )
    assert scores[1] == NEG_INF
    assert np.isclose(scores[2], items[2] @ user)
