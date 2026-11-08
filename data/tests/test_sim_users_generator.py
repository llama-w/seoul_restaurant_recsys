import ast
import inspect
from collections import Counter

import pytest

from seed_restaurants.generator import (
    CATEGORY_CODES,
    HOTSPOTS,
    SEOUL_BOUNDS,
)
from sim_users import generator
from sim_users.generator import generate_personas

MIN_LNG, MIN_LAT, MAX_LNG, MAX_LAT = SEOUL_BOUNDS


def _in_bounds(point: tuple[float, float]) -> bool:
    lng, lat = point
    return MIN_LNG <= lng <= MAX_LNG and MIN_LAT <= lat <= MAX_LAT


def test_same_arguments_produce_identical_results():
    assert generate_personas(200, seed=7) == generate_personas(200, seed=7)


def test_different_seed_produces_different_results():
    assert generate_personas(200, seed=7) != generate_personas(200, seed=8)


def test_length_and_unique_sequential_ids():
    personas = generate_personas(50, seed=1, start_id=500)
    assert len(personas) == 50
    assert [p.user_id for p in personas] == list(range(500, 550))


def test_default_start_id_is_one_million():
    assert generate_personas(1, seed=1)[0].user_id == 1_000_000


def test_zero_count_is_empty_and_negative_raises():
    assert generate_personas(0, seed=1) == []
    with pytest.raises(ValueError):
        generate_personas(-1, seed=1)


def test_category_pref_keys_match_category_codes():
    for p in generate_personas(200, seed=3):
        assert set(p.category_pref) == set(CATEGORY_CODES)
        assert len(p.category_pref) == len(CATEGORY_CODES)


def test_category_pref_is_non_negative_and_sums_to_one():
    for p in generate_personas(200, seed=3):
        assert all(v >= 0 for v in p.category_pref.values())
        assert sum(p.category_pref.values()) == pytest.approx(1.0, abs=1e-9)


def test_price_tier_and_distance_sensitivity_ranges():
    for p in generate_personas(500, seed=4):
        assert p.price_tier in {1, 2, 3}
        assert 0 <= p.distance_sensitivity <= 1


def test_home_and_work_are_inside_seoul_bounds():
    for p in generate_personas(500, seed=5):
        assert _in_bounds(p.home)
        assert _in_bounds(p.work)


def test_most_users_have_a_dominant_category():
    personas = generate_personas(2000, seed=11)
    dominant = sum(1 for p in personas if max(p.category_pref.values()) >= 0.25)
    assert dominant / len(personas) >= 0.80


def test_mean_preference_follows_category_weights_with_korean_largest():
    personas = generate_personas(2000, seed=11)
    mean = {
        c: sum(p.category_pref[c] for p in personas) / len(personas)
        for c in CATEGORY_CODES
    }
    assert max(mean, key=mean.get) == "KOREAN"


def test_homes_are_not_concentrated_in_one_hotspot():
    personas = generate_personas(2000, seed=11)

    def nearest(point: tuple[float, float]) -> str:
        return min(
            HOTSPOTS,
            key=lambda h: (h.lng - point[0]) ** 2 + (h.lat - point[1]) ** 2,
        ).name

    counts = Counter(nearest(p.home) for p in personas)
    assert counts.most_common(1)[0][1] / len(personas) < 0.30


def test_home_differs_from_work():
    assert all(p.home != p.work for p in generate_personas(2000, seed=11))


def test_generator_module_does_not_import_db_modules():
    tree = ast.parse(inspect.getsource(generator))
    imported: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            imported |= {a.name.split(".")[0] for a in node.names}
        elif isinstance(node, ast.ImportFrom) and node.module:
            imported.add(node.module.split(".")[0])
    assert "psycopg" not in imported
    assert not imported & {"db", "loader"}
    assert "seed_restaurants" in imported  # 상수 단일 출처
    for node in ast.walk(tree):
        if isinstance(node, ast.ImportFrom) and node.module:
            assert not node.module.startswith("seed_restaurants.db")
            assert not node.module.startswith("seed_restaurants.loader")
