"""스코어러와 순위. 세 방법(ALS/인기순/거리순)이 같은 후보, 같은 동점 규칙을 쓴다.

거리 점수 함수는 학습 구간 이력 좌표와 화면 중심만 입력으로 받는다 (정답 누설 방지).
"""

from collections import defaultdict

import numpy as np

from app.domain.eval_config import KM_PER_DEG_LAT, KM_PER_DEG_LNG
from app.domain.signals import PairSignal


def distance_km(lng1, lat1, lng2, lat2):
    dx = (np.asarray(lng1) - np.asarray(lng2)) * KM_PER_DEG_LNG
    dy = (np.asarray(lat1) - np.asarray(lat2)) * KM_PER_DEG_LAT
    return np.hypot(dx, dy)


def rank(candidates: np.ndarray, scores: np.ndarray) -> np.ndarray:
    """점수 내림차순, 동점은 restaurant_id 오름차순. -inf 는 맨 아래."""
    order = np.lexsort((candidates, -scores))
    return candidates[order]


def candidates_excluding(catalog_ids: np.ndarray, seen: set[int]) -> np.ndarray:
    if not seen:
        return np.sort(catalog_ids)
    mask = ~np.isin(catalog_ids, np.fromiter(seen, dtype=np.int64, count=len(seen)))
    return np.sort(catalog_ids[mask])


def popularity_counts(train_pairs: list[PairSignal]) -> dict[int, int]:
    """학습 쌍에서 그 음식점을 접촉한 서로 다른 유저 수."""
    users: dict[int, set[int]] = defaultdict(set)
    for p in train_pairs:
        users[p.restaurant_id].add(p.user_id)
    return {rid: len(u) for rid, u in users.items()}


def popularity_scores(candidates: np.ndarray, counts: dict[int, int]) -> np.ndarray:
    return np.array([counts.get(int(c), 0) for c in candidates], dtype=np.float64)


def als_scores_by_rows(
    user_vector: np.ndarray, rows: np.ndarray, item_factors: np.ndarray
) -> np.ndarray:
    """rows[i] 는 후보 i 의 item_factors 행 번호 (벡터가 없으면 -1 → -inf, 맨 아래)."""
    scores = np.full(len(rows), -np.inf, dtype=np.float64)
    known = rows >= 0
    if known.any():
        scores[known] = item_factors[rows[known]] @ user_vector
    return scores


def als_scores(
    user_vector: np.ndarray,
    item_index: dict[int, int],
    item_factors: np.ndarray,
    candidates: np.ndarray,
) -> np.ndarray:
    rows = np.array([item_index.get(int(c), -1) for c in candidates], dtype=np.int64)
    return als_scores_by_rows(user_vector, rows, item_factors)


def history_distance_scores(
    cand_lng: np.ndarray,
    cand_lat: np.ndarray,
    history_lng: np.ndarray,
    history_lat: np.ndarray,
) -> np.ndarray:
    """전체 평가: 유저 학습 이력 중 가장 가까운 곳까지 거리 (가까울수록 높은 점수)."""
    d = distance_km(
        cand_lng[:, None], cand_lat[:, None], history_lng[None, :], history_lat[None, :]
    )
    return -d.min(axis=1)


def screen_distance_scores(
    cand_lng: np.ndarray, cand_lat: np.ndarray, center_lng: float, center_lat: float
) -> np.ndarray:
    """화면 평가: 화면 중심까지 거리 (가까울수록 높은 점수)."""
    return -distance_km(cand_lng, cand_lat, center_lng, center_lat)
