from dataclasses import dataclass

import numpy as np
from scipy import sparse

from app.domain.signals import PairSignal, confidence, strength


@dataclass(frozen=True)
class InteractionMatrix:
    user_ids: list[int]  # 행 i 의 원래 user_id (오름차순)
    restaurant_ids: list[int]  # 열 j 의 원래 restaurant_id (오름차순)
    matrix: sparse.csr_matrix  # (유저 × 음식점), 값 = 신뢰도 c


def build_matrix(pairs: list[PairSignal], alpha: float) -> InteractionMatrix:
    user_ids = sorted({p.user_id for p in pairs})
    restaurant_ids = sorted({p.restaurant_id for p in pairs})
    u_index = {uid: i for i, uid in enumerate(user_ids)}
    r_index = {rid: i for i, rid in enumerate(restaurant_ids)}
    rows = [u_index[p.user_id] for p in pairs]
    cols = [r_index[p.restaurant_id] for p in pairs]
    vals = np.array([confidence(strength(p), alpha) for p in pairs], dtype=np.float32)
    m = sparse.csr_matrix(
        (vals, (rows, cols)), shape=(len(user_ids), len(restaurant_ids))
    )
    m.sort_indices()
    return InteractionMatrix(user_ids, restaurant_ids, m)
