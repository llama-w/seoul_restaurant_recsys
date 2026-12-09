"""fold_in(domain, numpy) 을 implicit 과 비교한다. domain 은 implicit 을 import 하지 않으므로 여기 둔다."""

from datetime import UTC, datetime, timedelta

import numpy as np
from implicit.cpu.als import AlternatingLeastSquares
from scipy import sparse

from app.adapter.outbound.factorization.implicit_trainer import ImplicitFactorTrainer
from app.domain.fold_in import fold_in, user_confidences
from app.domain.matrix import build_matrix
from app.domain.params import AlsParams
from app.domain.signals import InteractionEvent, bundle_pairs


def test_fold_in_matches_implicit_recalculate_user():
    rng = np.random.default_rng(1)
    y = rng.normal(size=(5, 3)).astype(np.float32)
    rows, confidences, reg = [0, 2, 4], [11.0, 3.0, 41.0], 0.05
    model = AlternatingLeastSquares(factors=3, regularization=reg, alpha=1.0)
    model.item_factors = y
    model.user_factors = np.zeros((1, 3), dtype=np.float32)
    user_items = sparse.csr_matrix(
        (np.array(confidences, dtype=np.float32), (np.zeros(3, dtype=int), rows)),
        shape=(1, 5),
    )

    expected = model.recalculate_user(0, user_items)
    got = fold_in(y, y.T @ y, rows, confidences, reg)

    np.testing.assert_allclose(got, expected, atol=1e-4)


def _synthetic_events(users=400, items=150, seed=3):
    """업종(5개) 취향이 있는 유저가 같은 업종 음식점을 주로 고르는 합성 이벤트."""
    rng = np.random.default_rng(seed)
    item_group = rng.integers(0, 5, size=items)
    t0 = datetime(2026, 10, 1, tzinfo=UTC)
    events = []
    for u in range(1, users + 1):
        group = rng.integers(0, 5)
        liked = np.flatnonzero(item_group == group)
        picks = list(rng.choice(liked, size=min(8, len(liked)), replace=False))
        picks += list(rng.choice(items, size=3, replace=False))
        for k, i in enumerate(picks):
            kind = rng.choice(["CLICK", "VISIT", "REVIEW"], p=[0.5, 0.3, 0.2])
            rating = int(rng.integers(1, 6)) if kind == "REVIEW" else None
            events.append(
                InteractionEvent(u, int(i) + 1, kind, rating, t0 + timedelta(hours=k))
            )
    return events


def _cosine(a, b):
    return float(a @ b / (np.linalg.norm(a) * np.linalg.norm(b)))


def test_fold_in_of_training_user_is_close_to_trained_vector():
    events = _synthetic_events()
    params = AlsParams(factors=16, regularization=0.01, iterations=15, alpha=10)
    matrix = build_matrix(bundle_pairs(events), params.alpha)
    factors = ImplicitFactorTrainer().train(matrix, params)
    y = factors.item_factors
    yty = y.T @ y
    index = {rid: j for j, rid in enumerate(matrix.restaurant_ids)}

    cosines = []
    for row, user_id in enumerate(matrix.user_ids):
        user_events = [e for e in events if e.user_id == user_id]
        pairs = user_confidences(user_events, index, params.alpha)
        x = fold_in(
            y, yty, [r for r, _ in pairs], [c for _, c in pairs], params.regularization
        )
        cosines.append(_cosine(x, factors.user_factors[row]))

    cosines = np.array(cosines)
    print(
        f"cosine min={cosines.min():.4f} p05={np.percentile(cosines, 5):.4f} median={np.median(cosines):.4f}"
    )
    assert np.median(cosines) >= 0.95
    assert cosines.min() >= 0.95
