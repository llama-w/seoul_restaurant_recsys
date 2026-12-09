from collections import Counter

from seed_restaurants.generator import (
    CATEGORY_CODES,
    HOTSPOTS,
    SEOUL_BOUNDS,
    generate_restaurants,
)

MIN_LNG, MIN_LAT, MAX_LNG, MAX_LAT = SEOUL_BOUNDS


def test_same_seed_and_count_produce_identical_results():
    assert generate_restaurants(500, seed=7) == generate_restaurants(500, seed=7)


def test_different_seed_produces_different_results():
    assert generate_restaurants(500, seed=7) != generate_restaurants(500, seed=8)


def test_generates_exact_count_with_unique_source_ids():
    restaurants = generate_restaurants(1000, seed=1)

    assert len(restaurants) == 1000
    assert len({r.source_id for r in restaurants}) == 1000
    assert restaurants[0].source_id == "syn-000001"


def test_all_points_are_within_seoul_bounds():
    for r in generate_restaurants(5000, seed=2):
        assert MIN_LNG <= r.lng <= MAX_LNG
        assert MIN_LAT <= r.lat <= MAX_LAT


def test_all_categories_are_valid_codes():
    restaurants = generate_restaurants(2000, seed=3)

    assert {r.category_code for r in restaurants} <= set(CATEGORY_CODES)
    assert all(r.raw_category == f"SYN_{r.category_code}" for r in restaurants)


def test_korean_is_the_most_common_category():
    counts = Counter(r.category_code for r in generate_restaurants(20000, seed=4))

    assert counts.most_common(1)[0][0] == "KOREAN"


def test_density_is_higher_near_hotspots_than_in_outskirts():
    restaurants = generate_restaurants(20000, seed=5)
    gangnam = next(h for h in HOTSPOTS if h.name == "강남")
    outskirt = (126.80, 37.65)  # 서울 외곽(북서쪽), 핫스팟 없음
    radius = 0.03

    def near(center):
        return sum(
            1
            for r in restaurants
            if (r.lng - center[0]) ** 2 + (r.lat - center[1]) ** 2 <= radius**2
        )

    assert near((gangnam.lng, gangnam.lat)) > 5 * max(near(outskirt), 1)


def test_inactive_ratio_is_about_five_percent():
    restaurants = generate_restaurants(10000, seed=6)

    inactive_ratio = sum(1 for r in restaurants if not r.is_active) / len(restaurants)
    assert 0.04 <= inactive_ratio <= 0.06


def test_names_are_unique():
    restaurants = generate_restaurants(3000, seed=9)

    assert len({r.name for r in restaurants}) == 3000
