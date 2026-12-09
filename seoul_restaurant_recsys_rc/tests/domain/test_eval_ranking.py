import inspect

import numpy as np

from app.domain import ranking
from app.domain.catalog import Catalog
from app.domain.ranking import (
    als_scores,
    candidates_excluding,
    distance_km,
    history_distance_scores,
    popularity_counts,
    popularity_scores,
    rank,
    screen_distance_scores,
)
from app.domain.signals import PairSignal


def pair(u, r):
    return PairSignal(u, r, False, None)


def test_popularity_counts_distinct_users_only():
    # 같은 유저가 같은 음식점에 여러 이벤트 → 쌍은 하나라 1. 테스트 쌍은 입력에 없다.
    pairs = [pair(1, 10), pair(2, 10), pair(3, 10), pair(1, 20)]
    counts = popularity_counts(pairs)
    assert counts == {10: 3, 20: 1}
    scores = popularity_scores(np.array([10, 20, 30]), counts)
    assert scores.tolist() == [3, 1, 0]


def test_rank_ties_by_restaurant_id_ascending():
    cands = np.array([5, 3, 9, 1])
    scores = np.array([1.0, 1.0, 2.0, 1.0])
    assert rank(cands, scores).tolist() == [9, 1, 3, 5]


def test_candidates_exclude_seen():
    out = candidates_excluding(np.array([1, 2, 3, 4]), {2, 4})
    assert out.tolist() == [1, 3]


def test_global_distance_uses_nearest_history_point():
    # 두 거점 (0,0) 과 (1,0) 근처, 중간 (0.5,0) 은 뒤로 밀린다
    hist_lng, hist_lat = np.array([0.0, 1.0]), np.array([0.0, 0.0])
    cands = np.array([1, 2, 3])
    lng = np.array([0.5, 0.01, 0.99])
    lat = np.zeros(3)
    scores = history_distance_scores(lng, lat, hist_lng, hist_lat)
    assert rank(cands, scores).tolist() == [2, 3, 1]


def test_screen_distance_closer_is_higher():
    cands = np.array([1, 2, 3])
    lng = np.array([127.00, 127.02, 127.01])
    lat = np.array([37.5, 37.5, 37.5])
    scores = screen_distance_scores(lng, lat, 127.0, 37.5)
    assert rank(cands, scores).tolist() == [1, 3, 2]


def test_distance_functions_take_no_persona():
    for fn in (history_distance_scores, screen_distance_scores):
        names = " ".join(inspect.signature(fn).parameters)
        assert "persona" not in names and "home" not in names and "work" not in names
    assert "persona" not in inspect.getsource(ranking).lower()


def test_km_constants_used():
    assert distance_km(1.0, 0.0, 0.0, 0.0) == 88.2
    assert distance_km(0.0, 1.0, 0.0, 0.0) == 111.2


def test_als_unknown_restaurants_rank_last_even_below_negative_scores():
    item_index = {10: 0, 20: 1}
    item_factors = np.array([[-1.0], [-2.0]], dtype=np.float32)
    user = np.array([1.0], dtype=np.float32)
    cands = np.array([5, 10, 20])  # 5 는 벡터 없음
    scores = als_scores(user, item_index, item_factors, cands)
    assert rank(cands, scores).tolist() == [10, 20, 5]
    pop = popularity_scores(cands, {10: 2})
    assert pop.tolist() == [0, 2, 0]
    assert rank(cands, pop).tolist() == [10, 5, 20]  # 0점은 맨 아래, 동점은 id 순


def test_catalog_sorted_and_coords():
    cat = Catalog.from_rows([(9, "CAFE", 127.1, 37.6), (2, "KOREAN", 127.0, 37.5)])
    assert cat.restaurant_ids.tolist() == [2, 9]
    lng, lat = cat.coords(np.array([9, 2]))
    assert lng.tolist() == [127.1, 127.0]
    assert lat.tolist() == [37.6, 37.5]
    assert cat.category_codes == ["KOREAN", "CAFE"]
