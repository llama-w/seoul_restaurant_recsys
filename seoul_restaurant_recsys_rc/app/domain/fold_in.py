"""학습된 아이템 벡터를 고정하고 유저 벡터 하나만 다시 계산한다 (implicit ALS 유저 갱신 한 단계와 같은 식)."""

from collections.abc import Mapping, Sequence

import numpy as np

from app.domain.signals import InteractionEvent, bundle_pairs, confidence, strength


def user_confidences(
    events: Sequence[InteractionEvent],
    item_index: Mapping[int, int],
    alpha: float,
) -> list[tuple[int, float]]:
    """한 유저의 이벤트 → (아이템 행 번호, 신뢰도 c). 학습과 같은 쌍 묶기·강도·신뢰도 규칙.
    모델에 벡터가 없는 음식점은 뺀다. 결과는 음식점 id 순."""
    return [
        (item_index[p.restaurant_id], confidence(strength(p), alpha))
        for p in bundle_pairs(list(events))
        if p.restaurant_id in item_index
    ]


def fold_in(
    y: np.ndarray,
    yty: np.ndarray,
    rows: Sequence[int],
    confidences: Sequence[float],
    regularization: float,
) -> np.ndarray:
    """x = solve(YᵀY + λI + Σ (cᵢ − 1) yᵢyᵢᵀ, Σ cᵢ yᵢ). 선호 p=1 인 쌍만 받는다."""
    if len(rows) == 0:
        raise ValueError("fold_in needs at least one pair")
    if len(rows) != len(confidences):
        raise ValueError("rows and confidences must have the same length")
    factors = y.shape[1]
    yu = np.asarray(y[list(rows)], dtype=np.float64)
    c = np.asarray(confidences, dtype=np.float64)
    a = np.asarray(yty, dtype=np.float64) + regularization * np.eye(factors)
    a += (yu * (c - 1)[:, None]).T @ yu
    b = c @ yu
    return np.linalg.solve(a, b).astype(np.float32)
