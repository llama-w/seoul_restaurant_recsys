"""취향 복원 일치도. 순위/상관은 numpy 만 쓴다 (통계 라이브러리 미사용)."""

from collections import defaultdict
from collections.abc import Mapping, Sequence

import numpy as np

from app.domain.signals import PairSignal, strength


def rank_average(x: np.ndarray) -> np.ndarray:
    """1부터 시작하는 순위. 동점은 평균 순위."""
    x = np.asarray(x, dtype=np.float64)
    order = np.argsort(x, kind="mergesort")
    ranks = np.empty(len(x), dtype=np.float64)
    sorted_x = x[order]
    i = 0
    while i < len(x):
        j = i
        while j + 1 < len(x) and sorted_x[j + 1] == sorted_x[i]:
            j += 1
        ranks[order[i : j + 1]] = (i + j) / 2 + 1
        i = j + 1
    return ranks


def spearman(a: np.ndarray, b: np.ndarray) -> float:
    """순위의 피어슨 상관. 한쪽이라도 분산 0 이면 0."""
    ra, rb = rank_average(a), rank_average(b)
    da, db = ra - ra.mean(), rb - rb.mean()
    denom = np.sqrt((da**2).sum() * (db**2).sum())
    if denom == 0:
        return 0.0
    return float((da * db).sum() / denom)


def category_affinity(
    user_factors: np.ndarray,
    item_factors: np.ndarray,
    item_category: np.ndarray,
    n_categories: int,
) -> np.ndarray:
    """(유저 × 업종). 업종 안 음식점 점수의 평균 = 업종 벡터 평균과 유저 벡터의 내적.

    벡터가 있는 음식점이 하나도 없는 업종은 0.0 이다.
    """
    cat_mean = np.zeros((n_categories, item_factors.shape[1]), dtype=np.float64)
    for c in range(n_categories):
        rows = item_factors[item_category == c]
        if len(rows):
            cat_mean[c] = rows.mean(axis=0)
    return user_factors.astype(np.float64) @ cat_mean.T


def _normalize(v: np.ndarray) -> np.ndarray:
    total = v.sum()
    return v / total if total > 0 else v


def popularity_taste(
    train_pairs: Sequence[PairSignal],
    category_of: Mapping[int, str],
    categories: Sequence[str],
) -> np.ndarray:
    """학습 쌍 전체의 업종 분포. 모든 유저에게 같은 값."""
    index = {c: i for i, c in enumerate(categories)}
    v = np.zeros(len(categories))
    for p in train_pairs:
        v[index[category_of[p.restaurant_id]]] += 1
    return _normalize(v)


def history_taste(
    train_pairs: Sequence[PairSignal],
    category_of: Mapping[int, str],
    categories: Sequence[str],
) -> dict[int, np.ndarray]:
    """유저별 학습 쌍을 강도 r 로 합산한 업종 분포."""
    index = {c: i for i, c in enumerate(categories)}
    acc: dict[int, np.ndarray] = defaultdict(lambda: np.zeros(len(categories)))
    for p in train_pairs:
        acc[p.user_id][index[category_of[p.restaurant_id]]] += strength(p)
    return {u: _normalize(v) for u, v in acc.items()}


def taste_metrics(recovered: np.ndarray, truth: np.ndarray) -> dict[str, float]:
    """recovered, truth: (유저 × 업종). 업종 순서가 동점 규칙이다 (argmax 는 앞 업종)."""
    n = len(recovered)
    if n == 0:
        return {"spearman_mean": 0.0, "top1_accuracy": 0.0}
    rho = [spearman(recovered[i], truth[i]) for i in range(n)]
    top1 = np.argmax(recovered, axis=1) == np.argmax(truth, axis=1)
    return {"spearman_mean": float(np.mean(rho)), "top1_accuracy": float(top1.mean())}


def taste_users(model_user_ids: Sequence[int], persona_user_ids: set[int]) -> list[int]:
    """페르소나가 있고 학습으로 유저 벡터가 있는 유저."""
    return sorted(u for u in model_user_ids if u in persona_user_ids)
