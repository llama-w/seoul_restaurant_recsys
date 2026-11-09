import numpy as np
import pytest

from app.domain.catalog import Catalog
from app.domain.eval_config import KM_PER_DEG_LAT, KM_PER_DEG_LNG, EvalConfig
from app.domain.screens import build_screen_cases, make_screen

CFG = EvalConfig()


def test_same_inputs_same_center_other_seed_differs():
    a = make_screen(42, 1, 100, 127.0, 37.5, CFG)
    b = make_screen(42, 1, 100, 127.0, 37.5, CFG)
    c = make_screen(43, 1, 100, 127.0, 37.5, CFG)
    assert (a.center_lng, a.center_lat) == (b.center_lng, b.center_lat)
    assert (a.center_lng, a.center_lat) != (c.center_lng, c.center_lat)


@pytest.mark.parametrize("seed", range(5))
def test_positive_always_inside_bbox_and_jitter_bounded(seed):
    for user in range(1, 40):
        for rest in (7, 12345):
            s = make_screen(seed, user, rest, 127.0, 37.5, CFG)
            assert s.contains(np.array([127.0]), np.array([37.5]))[0]
            dx = abs(s.center_lng - 127.0) * KM_PER_DEG_LNG
            dy = abs(s.center_lat - 37.5) * KM_PER_DEG_LAT
            assert dx <= 0.25 * 3.0 + 1e-9
            assert dy <= 0.25 * 3.0 + 1e-9


def test_km_constants():
    assert KM_PER_DEG_LNG == 88.2
    assert KM_PER_DEG_LAT == 111.2


def grid_catalog(n_side=6, step_km=0.1):
    rows = []
    rid = 1
    for i in range(n_side):
        for j in range(n_side):
            rows.append(
                (
                    rid,
                    "KOREAN",
                    127.0 + i * step_km / KM_PER_DEG_LNG,
                    37.5 + j * step_km / KM_PER_DEG_LAT,
                )
            )
            rid += 1
    return Catalog.from_rows(rows)


def test_candidates_inside_bbox_only_and_exclude_seen():
    cat = grid_catalog()  # 6x6 격자 (한 변 0.5km) 가 모두 한 화면(3km) 안
    cases, skipped = build_screen_cases(cat, {1: [1]}, {1: {2, 3}}, seed=1, config=CFG)
    assert skipped == 0
    assert len(cases) == 1
    case = cases[0]
    assert 2 not in case.candidates and 3 not in case.candidates
    lng, lat = cat.coords(case.candidates)
    assert case.screen.contains(lng, lat).all()
    assert len(case.candidates) == 36 - 2
    assert case.candidates.tolist() == sorted(case.candidates.tolist())


def test_positives_inside_screen_only():
    rows = [(1, "A", 127.0, 37.5), (2, "A", 127.0 + 0.5 / 88.2, 37.5)]
    rows += [(3, "A", 127.0 + 50 / 88.2, 37.5)]  # 화면 밖
    rows += [(10 + i, "A", 127.0 + i * 0.01 / 88.2, 37.5) for i in range(12)]
    cat = Catalog.from_rows(rows)
    cases, _ = build_screen_cases(cat, {1: [1, 2, 3]}, {1: set()}, seed=1, config=CFG)
    by_rest = {c.restaurant_id: c for c in cases}
    assert by_rest[1].positives == {1, 2}
    assert 3 not in by_rest[1].positives and 3 not in by_rest[2].positives


def test_small_candidate_screens_skipped_and_counted():
    rows = [(i, "A", 127.0 + i * 0.001, 37.5) for i in range(1, 6)]  # 5개뿐
    cat = Catalog.from_rows(rows)
    cases, skipped = build_screen_cases(cat, {1: [1], 2: [2]}, {}, seed=1, config=CFG)
    assert cases == []
    assert skipped == 2
