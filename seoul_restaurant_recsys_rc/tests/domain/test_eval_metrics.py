import math

import pytest

from app.domain.metrics import average_metrics, ranking_metrics


def ids(n, positive_positions):
    ranked = list(range(100, 100 + n))
    return ranked, {ranked[i - 1] for i in positive_positions}


def test_precision_and_recall():
    ranked, _ = ids(10, [])
    positives = {100, 101, 900, 901}  # 상위 10개에 2개, 총 4개
    m = ranking_metrics(ranked, positives, k=10)
    assert m.precision == 0.2
    assert m.recall == 0.5


def test_ndcg_positions_1_and_3():
    ranked, positives = ids(10, [1, 3])
    m = ranking_metrics(ranked, positives, k=10)
    expected = (1 + 1 / math.log2(4)) / (1 + 1 / math.log2(3))
    assert m.ndcg == pytest.approx(expected)
    assert m.ndcg == pytest.approx(0.9197, abs=1e-4)


def test_ndcg_perfect_and_zero():
    ranked, positives = ids(10, [1, 2, 3])
    assert ranking_metrics(ranked, positives, k=10).ndcg == pytest.approx(1.0)
    m = ranking_metrics(ranked, {999}, k=10)
    assert (m.precision, m.recall, m.ndcg) == (0, 0, 0)


def test_twelve_positives_all_in_top_ten():
    ranked = list(range(1, 13))
    m = ranking_metrics(ranked, set(ranked), k=10)
    assert m.ndcg == pytest.approx(1.0)
    assert m.recall == pytest.approx(10 / 12)
    assert m.precision == 1.0


def test_k_must_be_positive():
    with pytest.raises(ValueError):
        ranking_metrics([1, 2], {1}, k=0)


def test_average_metrics_keys_and_values():
    ranked, positives = ids(10, [1])
    a = ranking_metrics(ranked, positives, k=10)
    b = ranking_metrics(ranked, {999}, k=10)
    out = average_metrics([a, b], k=10)
    assert set(out) == {"precision@10", "recall@10", "ndcg@10"}
    assert out["recall@10"] == 0.5
