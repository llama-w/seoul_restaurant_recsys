import ast
import inspect

import pytest

from seed_restaurants.generator import CATEGORY_CODES
from sim_users import generator
from sim_users.generator import generate_personas

# 실제 활성 음식점 위치 대신: 서울(위도 37.5대) 50곳, 수원(위도 37.2대) 50곳
SEOUL = [(126.95 + i * 0.002, 37.55) for i in range(50)]
SUWON = [(127.00 + i * 0.002, 37.26) for i in range(50)]
ANCHORS = SEOUL + SUWON


def test_same_arguments_produce_identical_results():
    assert generate_personas(200, seed=7, anchors=ANCHORS) == generate_personas(
        200, seed=7, anchors=ANCHORS
    )


def test_different_seed_produces_different_results():
    assert generate_personas(200, seed=7, anchors=ANCHORS) != generate_personas(
        200, seed=8, anchors=ANCHORS
    )


def test_length_and_unique_sequential_ids():
    personas = generate_personas(50, seed=1, start_id=500, anchors=ANCHORS)
    assert len(personas) == 50
    assert [p.user_id for p in personas] == list(range(500, 550))


def test_default_start_id_is_one_million():
    assert generate_personas(1, seed=1, anchors=ANCHORS)[0].user_id == 1_000_000


def test_zero_count_is_empty_and_negative_raises():
    assert generate_personas(0, seed=1, anchors=ANCHORS) == []
    with pytest.raises(ValueError):
        generate_personas(-1, seed=1, anchors=ANCHORS)


def test_category_pref_keys_match_category_codes():
    for p in generate_personas(200, seed=3, anchors=ANCHORS):
        assert set(p.category_pref) == set(CATEGORY_CODES)
        assert len(p.category_pref) == len(CATEGORY_CODES)


def test_category_pref_is_non_negative_and_sums_to_one():
    for p in generate_personas(200, seed=3, anchors=ANCHORS):
        assert all(v >= 0 for v in p.category_pref.values())
        assert sum(p.category_pref.values()) == pytest.approx(1.0, abs=1e-9)


def test_price_tier_and_distance_sensitivity_ranges():
    for p in generate_personas(500, seed=4, anchors=ANCHORS):
        assert p.price_tier in {1, 2, 3}
        assert 0 <= p.distance_sensitivity <= 1


def test_home_and_work_are_drawn_from_the_given_restaurant_locations():
    for p in generate_personas(500, seed=5, anchors=ANCHORS):
        assert p.home in ANCHORS
        assert p.work in ANCHORS


def test_no_restaurant_locations_raises():
    with pytest.raises(ValueError):
        generate_personas(1, seed=1, anchors=[])


def test_most_users_have_a_dominant_category():
    personas = generate_personas(2000, seed=11, anchors=ANCHORS)
    dominant = sum(1 for p in personas if max(p.category_pref.values()) >= 0.25)
    assert dominant / len(personas) >= 0.80


def test_mean_preference_follows_category_weights_with_korean_largest():
    personas = generate_personas(2000, seed=11, anchors=ANCHORS)
    mean = {
        c: sum(p.category_pref[c] for p in personas) / len(personas)
        for c in CATEGORY_CODES
    }
    assert max(mean, key=mean.get) == "KOREAN"


def test_homes_spread_over_every_region_with_restaurants():
    personas = generate_personas(2000, seed=11, anchors=ANCHORS)

    in_suwon = sum(1 for p in personas if p.home in SUWON) / len(personas)

    assert 0.4 < in_suwon < 0.6


def test_home_differs_from_work():
    assert all(
        p.home != p.work for p in generate_personas(2000, seed=11, anchors=ANCHORS)
    )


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
