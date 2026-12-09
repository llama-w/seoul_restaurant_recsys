import numpy as np
from scipy import sparse

from app.adapter.outbound.factorization.implicit_trainer import ImplicitFactorTrainer
from app.domain.matrix import InteractionMatrix
from app.domain.params import AlsParams


def two_groups(held_out=True):
    """유저 0-9 는 음식점 0-9(A), 유저 10-19 는 음식점 10-19(B). 유저 0 은 A 음식점 0 을 안 봤다."""
    rng = np.random.default_rng(0)
    m = np.zeros((20, 20), dtype=np.float32)
    for u in range(20):
        base = 0 if u < 10 else 10
        for i in range(base, base + 10):
            if rng.random() < 0.7:
                m[u, i] = 41
    m[0, 0] = 0
    m[0, 1] = 41  # 유저 0 이 비지 않게
    return InteractionMatrix(list(range(20)), list(range(20)), sparse.csr_matrix(m))


PARAMS = AlsParams(factors=4, iterations=15, seed=42)


def test_learns_group_structure():
    f = ImplicitFactorTrainer().train(two_groups(), PARAMS)
    scores = f.item_factors @ f.user_factors[0]
    assert scores[0] > scores[10:].mean()  # 안 본 A 음식점 > B 음식점 평균


def test_same_seed_same_vectors_other_seed_differs():
    m = two_groups()
    a = ImplicitFactorTrainer().train(m, PARAMS)
    b = ImplicitFactorTrainer().train(m, PARAMS)
    c = ImplicitFactorTrainer().train(m, AlsParams(factors=4, iterations=15, seed=7))
    assert np.array_equal(a.user_factors, b.user_factors)
    assert np.array_equal(a.item_factors, b.item_factors)
    assert not np.array_equal(a.user_factors, c.user_factors)


def test_shapes_and_finite():
    m = two_groups()
    f = ImplicitFactorTrainer().train(m, PARAMS)
    assert f.user_factors.shape == (20, 4)
    assert f.item_factors.shape == (20, 4)
    assert np.isfinite(f.user_factors).all()
    assert np.isfinite(f.item_factors).all()
