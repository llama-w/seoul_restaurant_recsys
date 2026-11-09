from datetime import UTC, datetime, timedelta

import numpy as np
import pytest

from app.application.port_out.factor_trainer import Factors
from app.application.service.evaluate_als import (
    EvaluateAlsService,
    EvaluationInputError,
)
from app.domain.catalog import Catalog
from app.domain.params import AlsParams
from app.domain.signals import InteractionEvent

BASE = datetime(2026, 1, 1, tzinfo=UTC)
NOW = datetime(2026, 6, 1, tzinfo=UTC)


def ev(user, rest, kind, day, hour=0, rating=None):
    return InteractionEvent(
        user, rest, kind, rating, BASE + timedelta(days=day, hours=hour)
    )


def build_world():
    """유저 1..15 (쌍 10개, 마지막 쌍만 VISIT) + 배경 유저 둘 (모든 음식점을 학습에 한 번씩 덮는다)."""
    rows = [
        (i, "A" if i % 2 else "B", 127.0 + (i % 10) * 0.0005, 37.5 + (i // 10) * 0.0005)
        for i in range(1, 61)
    ]
    catalog = Catalog.from_rows(rows)
    events, positives = [], {}
    for u in range(1, 16):
        rests = [(3 * u + i) % 60 + 1 for i in range(10)]
        for i, r in enumerate(rests):
            events.append(ev(u, r, "CLICK", i))
        events.append(ev(u, rests[9], "VISIT", 9, hour=1))
        positives[u] = {rests[9]}
    for i in range(60):
        events.append(ev(100, i + 1, "CLICK", i))
        events.append(ev(101, 60 - i, "CLICK", i))
    personas = {u: {"A": 0.5, "B": 0.5} for u in list(range(1, 16)) + [100, 101]}
    return events, catalog, personas, positives


class Reader:
    def __init__(self, value):
        self.value = value

    def read_all(self):
        return self.value


class FakeRuns:
    def __init__(self):
        self.inserted = []

    def insert(self, params, trained_at, metrics=None):
        self.inserted.append((params, trained_at, metrics))
        return 7

    def delete(self, run_id):
        raise AssertionError("evaluation must not delete")


class SignTrainer:
    """양성 (유저, 음식점) 을 sign 점수, 나머지를 0 으로 매기는 학습기 fake. 받은 행렬을 기록한다."""

    def __init__(self, positives, sign=1.0):
        self.positives = positives
        self.sign = sign
        self.matrices = []

    def train(self, matrix, params):
        self.matrices.append(matrix)
        n_items = len(matrix.restaurant_ids)
        items = np.eye(n_items, dtype=np.float32)
        users = np.zeros((len(matrix.user_ids), n_items), dtype=np.float32)
        for row, u in enumerate(matrix.user_ids):
            for col, r in enumerate(matrix.restaurant_ids):
                if r in self.positives.get(u, ()):
                    users[row, col] = self.sign
        return Factors(users, items)


def make(events, catalog, personas, trainer, runs=None):
    runs = runs or FakeRuns()
    svc = EvaluateAlsService(
        reader=Reader(events),
        personas=Reader(personas),
        catalog=Reader(catalog),
        trainer=trainer,
        runs=runs,
        libs={"implicit": "x", "numpy": "y"},
        now=lambda: NOW,
    )
    return svc, runs


def test_matrix_has_no_cell_for_test_positive():
    events, catalog, personas, positives = build_world()
    trainer = SignTrainer(positives)
    svc, _ = make(events, catalog, personas, trainer)
    svc.run(AlsParams(factors=4))
    matrix = trainer.matrices[0]
    dense = matrix.matrix.toarray()
    uidx = {u: i for i, u in enumerate(matrix.user_ids)}
    ridx = {r: i for i, r in enumerate(matrix.restaurant_ids)}
    for u, rs in positives.items():
        for r in rs:
            assert dense[uidx[u], ridx[r]] == 0


def test_oracle_trainer_is_top_and_beats_baselines():
    events, catalog, personas, positives = build_world()
    svc, _ = make(events, catalog, personas, SignTrainer(positives))
    m = svc.run(AlsParams(factors=4)).metrics
    for proto in ("screen", "global"):
        als = m[proto]["als"]
        assert als["ndcg@10"] == pytest.approx(1.0)
        assert als["recall@10"] == pytest.approx(1.0)
        assert als["precision@10"] == pytest.approx(0.1)
        assert als["ndcg@10"] > m[proto]["popularity"]["ndcg@10"]
        assert als["ndcg@10"] > m[proto]["distance"]["ndcg@10"]
    assert m["screen"]["n_screens"] == 15
    assert m["screen"]["skipped_screens"] == 0
    assert m["screen"]["n_users"] == 15
    assert m["global"]["n_users"] == 15


def test_inverse_trainer_scores_zero():
    events, catalog, personas, positives = build_world()
    svc, _ = make(events, catalog, personas, SignTrainer(positives, sign=-1.0))
    m = svc.run(AlsParams(factors=4)).metrics
    for proto in ("screen", "global"):
        assert m[proto]["als"] == {
            "precision@10": 0.0,
            "recall@10": 0.0,
            "ndcg@10": 0.0,
        }


def test_metrics_structure_and_purpose_evaluation():
    events, catalog, personas, positives = build_world()
    svc, runs = make(events, catalog, personas, SignTrainer(positives))
    result = svc.run(AlsParams(factors=4))
    m = result.metrics
    keys3 = {"precision@10", "recall@10", "ndcg@10"}
    assert {"n_screens", "skipped_screens", "n_users"} <= set(m["screen"])
    for proto in ("screen", "global"):
        for method in ("als", "popularity", "distance"):
            assert set(m[proto][method]) == keys3
    assert m["taste"]["n_users"] == 17
    for method in ("als", "history", "popularity"):
        assert set(m["taste"][method]) == {"spearman_mean", "top1_accuracy"}
    assert m["data"] == {
        "train_pairs": 15 * 8 + 48 + 48,
        "test_pairs": 15 * 2 + 12 + 12,
        "eval_users": 15,
        "test_positives": 15,
        "cold_positive_rate": 0.0,
        "dropped_unknown_restaurant_pairs": 0,
    }
    ((params, trained_at, metrics),) = runs.inserted
    assert result.run_id == 7
    assert params["purpose"] == "evaluation"
    assert params["eval"]["k"] == 10
    assert params["factors"] == 4 and "weights" in params and "libs" in params
    assert trained_at == NOW
    assert metrics == m


@pytest.mark.parametrize("empty", ["events", "personas", "catalog"])
def test_empty_input_errors_without_writes(empty):
    events, catalog, personas, positives = build_world()
    args = {"events": events, "personas": personas, "catalog": catalog}
    args[empty] = (
        []
        if empty == "events"
        else ({} if empty == "personas" else Catalog.from_rows([]))
    )
    trainer = SignTrainer(positives)
    svc, runs = make(args["events"], args["catalog"], args["personas"], trainer)
    with pytest.raises(EvaluationInputError, match="sim_users"):
        svc.run(AlsParams(factors=4))
    assert runs.inserted == []
    assert trainer.matrices == []


def test_same_input_same_metrics():
    events, catalog, personas, positives = build_world()
    a, _ = make(events, catalog, personas, SignTrainer(positives))
    b, _ = make(list(reversed(events)), catalog, personas, SignTrainer(positives))
    assert a.run(AlsParams(factors=4)).metrics == b.run(AlsParams(factors=4)).metrics


def test_real_implicit_recovers_taste_better_than_popularity():
    from app.adapter.outbound.factorization.implicit_trainer import (
        ImplicitFactorTrainer,
    )

    rows = [
        (i, "A" if i <= 20 else "B", 127.0 + i * 0.0003, 37.5) for i in range(1, 41)
    ]
    catalog = Catalog.from_rows(rows)
    events, personas = [], {}
    for u in range(1, 41):
        base = 0 if u <= 20 else 20
        rng = np.random.default_rng(u)
        rests = (rng.choice(20, size=10, replace=False) + 1 + base).tolist()
        for i, r in enumerate(rests):
            events.append(ev(u, r, "CLICK", i))
        events.append(ev(u, rests[9], "VISIT", 9, hour=1))
        own, other = ("A", "B") if u <= 20 else ("B", "A")
        personas[u] = {own: 0.9, other: 0.1}
    svc, _ = make(events, catalog, personas, ImplicitFactorTrainer())
    taste = svc.run(AlsParams(factors=4, iterations=15, seed=42)).metrics["taste"]
    assert taste["als"]["spearman_mean"] > taste["popularity"]["spearman_mean"]
    assert taste["als"]["spearman_mean"] > 0.5
