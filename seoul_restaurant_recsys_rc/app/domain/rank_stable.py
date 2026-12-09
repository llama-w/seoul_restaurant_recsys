"""서빙용 재정렬. 동점과 벡터 없는 후보(-inf)는 입력 순서(= 인기순)를 유지한다.

평가용 `ranking.rank`(동점 restaurant_id 오름차순)와 다르다.
"""

from collections.abc import Sequence

import numpy as np

from app.domain.vectors import decode_vector


def rank_stable(candidates: Sequence[int], scores: Sequence[float]) -> list[int]:
    """점수 내림차순의 안정 정렬."""
    order = np.argsort(-np.asarray(scores, dtype=np.float64), kind="stable")
    return [candidates[i] for i in order]


def score_items(user_vector: bytes, item_vectors: Sequence[bytes | None]) -> np.ndarray:
    """점수 = 유저 벡터 · 음식점 벡터. 벡터가 없는 음식점은 -inf."""
    user = decode_vector(user_vector)
    scores = np.full(len(item_vectors), -np.inf, dtype=np.float64)
    known = [i for i, raw in enumerate(item_vectors) if raw is not None]
    if known:
        matrix = np.stack([decode_vector(item_vectors[i]) for i in known])
        scores[known] = matrix @ user
    return scores
