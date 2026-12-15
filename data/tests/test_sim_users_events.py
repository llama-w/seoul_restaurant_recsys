import ast
import inspect
import math
import time
from collections import Counter, defaultdict
from datetime import UTC, datetime, timedelta, timezone

import pytest

from seed_restaurants.generator import CATEGORY_CODES, generate_restaurants
from sim_users import events
from sim_users.events import RestaurantRef, generate_interactions
from sim_users.generator import Persona, generate_personas

END = datetime(2026, 1, 1, tzinfo=UTC)
CENTER = (127.0, 37.55)
KM_PER_LNG = 88.2
KM_PER_LAT = 111.2
ANCHORS = [(126.95 + i * 0.002, 37.5 + (i % 7) * 0.01) for i in range(100)]


def make_refs(count: int, seed: int = 1) -> list[RestaurantRef]:
    return [
        RestaurantRef(i, r.category_code, r.lng, r.lat)
        for i, r in enumerate(
            (r for r in generate_restaurants(count, seed) if r.is_active), start=1
        )
    ]


def uniform_pref() -> dict[str, float]:
    return {c: 1 / len(CATEGORY_CODES) for c in CATEGORY_CODES}


def focused_pref(category: str, share: float = 0.8) -> dict[str, float]:
    rest = (1 - share) / (len(CATEGORY_CODES) - 1)
    return {c: share if c == category else rest for c in CATEGORY_CODES}


def persona(user_id=1, pref=None, sensitivity=0.5, home=CENTER, work=CENTER):
    return Persona(
        user_id=user_id,
        category_pref=pref or uniform_pref(),
        price_tier=2,
        home=home,
        work=work,
        distance_sensitivity=sensitivity,
    )


def distance_km(a: tuple[float, float], b: tuple[float, float]) -> float:
    return math.hypot((a[0] - b[0]) * KM_PER_LNG, (a[1] - b[1]) * KM_PER_LAT)


@pytest.fixture(scope="module")
def refs():
    return make_refs(3000)


@pytest.fixture(scope="module")
def big_run(refs):
    personas = generate_personas(2000, seed=3, anchors=ANCHORS)
    return personas, generate_interactions(personas, refs, seed=3, end=END)


def test_same_arguments_produce_identical_results(refs):
    personas = generate_personas(50, seed=1, anchors=ANCHORS)
    a = generate_interactions(personas, refs, seed=5, end=END)
    b = generate_interactions(personas, refs, seed=5, end=END)
    assert a == b


def test_different_seed_produces_different_results(refs):
    personas = generate_personas(50, seed=1, anchors=ANCHORS)
    a = generate_interactions(personas, refs, seed=5, end=END)
    b = generate_interactions(personas, refs, seed=6, end=END)
    assert a != b


def test_empty_personas_or_restaurants_give_empty_list(refs):
    assert generate_interactions([], refs, seed=1, end=END) == []
    assert (
        generate_interactions(generate_personas(3, seed=1, anchors=ANCHORS), [], seed=1)
        == []
    )


@pytest.mark.parametrize("kwargs", [{"mean_events": 0}, {"days": 0}])
def test_invalid_mean_events_or_days_raise(refs, kwargs):
    with pytest.raises(ValueError):
        generate_interactions(
            generate_personas(3, seed=1, anchors=ANCHORS), refs, seed=1, **kwargs
        )


def test_ids_come_from_inputs(refs):
    personas = generate_personas(100, seed=2, anchors=ANCHORS)
    result = generate_interactions(personas, refs, seed=2, end=END)
    assert result
    user_ids = {p.user_id for p in personas}
    restaurant_ids = {r.restaurant_id for r in refs}
    assert all(i.user_id in user_ids for i in result)
    assert all(i.restaurant_id in restaurant_ids for i in result)


def test_rating_only_on_review_and_in_range(big_run):
    _, result = big_run
    for i in result:
        if i.event_type == "REVIEW":
            assert isinstance(i.rating, int) and 1 <= i.rating <= 5
        else:
            assert i.rating is None
        assert i.event_type in {"CLICK", "VISIT", "REVIEW"}


def test_occurred_at_is_aware_and_within_window(big_run):
    _, result = big_run
    start = END - timedelta(days=180)
    for i in result:
        assert i.occurred_at.tzinfo is not None
        assert i.occurred_at.utcoffset() == timedelta(0)
        assert start <= i.occurred_at <= END


def test_custom_end_and_days_window(refs):
    end = datetime(2025, 6, 1, tzinfo=UTC)
    result = generate_interactions(
        generate_personas(50, seed=1, anchors=ANCHORS), refs, seed=1, end=end, days=10
    )
    assert result
    assert all(end - timedelta(days=10) <= i.occurred_at <= end for i in result)


def test_naive_end_raises_value_error(refs):
    with pytest.raises(ValueError):
        generate_interactions(
            generate_personas(3, seed=1, anchors=ANCHORS),
            refs,
            seed=1,
            end=datetime(2026, 1, 1),  # noqa: DTZ001
        )


def test_non_utc_end_is_normalized_to_utc(refs):
    kst = timezone(timedelta(hours=9))
    end = datetime(2026, 1, 1, 9, 0, tzinfo=kst)  # 2026-01-01 00:00 UTC
    result = generate_interactions(
        generate_personas(50, seed=1, anchors=ANCHORS), refs, seed=1, end=end, days=10
    )
    assert result
    assert all(i.occurred_at.tzinfo == UTC for i in result)
    assert all(end - timedelta(days=10) <= i.occurred_at <= end for i in result)


def test_funnel_order_and_no_orphan_events(big_run):
    _, result = big_run
    pairs = defaultdict(dict)
    for i in result:
        pairs[(i.user_id, i.restaurant_id)][i.event_type] = i.occurred_at
    for kinds in pairs.values():
        assert "CLICK" in kinds
        if "VISIT" in kinds:
            assert kinds["CLICK"] <= kinds["VISIT"]
        if "REVIEW" in kinds:
            assert "VISIT" in kinds
            assert kinds["VISIT"] <= kinds["REVIEW"]


def test_at_most_one_event_per_kind_per_pair(big_run):
    _, result = big_run
    counts = Counter((i.user_id, i.restaurant_id, i.event_type) for i in result)
    assert max(counts.values()) == 1


def test_result_sorted_by_occurred_at(big_run):
    _, result = big_run
    keys = [i.occurred_at for i in result]
    assert keys == sorted(keys)


def test_mean_contacts_per_user_close_to_mean_events(big_run):
    personas, result = big_run
    contacts = Counter(i.user_id for i in result if i.event_type == "CLICK")
    mean = sum(contacts.values()) / len(personas)
    assert 24 <= mean <= 36  # 30 +- 20%


def test_funnel_counts_decrease_and_all_present(big_run):
    _, result = big_run
    counts = Counter(i.event_type for i in result)
    assert counts["CLICK"] >= counts["VISIT"] >= counts["REVIEW"] >= 1


def test_contacts_reflect_category_preference(refs):
    base = Counter(r.category_code for r in refs)["JAPANESE"] / len(refs)
    shares = []
    for seed in range(5):
        result = generate_interactions(
            [persona(pref=focused_pref("JAPANESE"))],
            refs,
            seed=seed,
            mean_events=60,
            end=END,
        )
        clicks = [i for i in result if i.event_type == "CLICK"]
        by_id = {r.restaurant_id: r.category_code for r in refs}
        shares.append(
            sum(by_id[i.restaurant_id] == "JAPANESE" for i in clicks) / len(clicks)
        )
    assert min(shares) > base * 2


def test_high_distance_sensitivity_contacts_are_closer(refs):
    by_id = {r.restaurant_id: r for r in refs}

    def mean_distance(sensitivity: float, seed: int) -> float:
        result = generate_interactions(
            [persona(sensitivity=sensitivity)],
            refs,
            seed=seed,
            mean_events=150,
            end=END,
        )
        dists = [
            distance_km(
                CENTER, (by_id[i.restaurant_id].lng, by_id[i.restaurant_id].lat)
            )
            for i in result
            if i.event_type == "CLICK"
        ]
        return sum(dists) / len(dists)

    for seed in range(5):
        assert mean_distance(0.95, seed) < mean_distance(0.05, seed)


def test_higher_preference_gets_higher_average_rating(big_run, refs):
    personas, result = big_run
    pref = {p.user_id: p.category_pref for p in personas}
    cat = {r.restaurant_id: r.category_code for r in refs}
    high, low = [], []
    for i in result:
        if i.event_type != "REVIEW":
            continue
        p = pref[i.user_id][cat[i.restaurant_id]]
        if p >= 0.25:
            high.append(i.rating)
        elif p < 0.05:
            low.append(i.rating)
    assert high and low
    assert sum(high) / len(high) > sum(low) / len(low) + 0.5


def test_caps_contacts_at_available_restaurants():
    few = make_refs(40)[:5]
    result = generate_interactions([persona()], few, seed=1, mean_events=100, end=END)
    clicks = [i for i in result if i.event_type == "CLICK"]
    assert len(clicks) == 5
    assert len({i.restaurant_id for i in clicks}) == 5


def test_scales_to_2000_users_and_10k_restaurants():
    refs = make_refs(11_000)
    assert len(refs) >= 10_000
    personas = generate_personas(2000, seed=1, anchors=ANCHORS)
    started = time.perf_counter()
    result = generate_interactions(personas, refs, seed=1, end=END)
    elapsed = time.perf_counter() - started
    assert result
    assert elapsed < 10


def test_events_module_does_not_import_db_modules():
    tree = ast.parse(inspect.getsource(events))
    imported: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            imported |= {a.name for a in node.names}
        elif isinstance(node, ast.ImportFrom) and node.module:
            imported.add(node.module)
    assert "psycopg" not in {m.split(".")[0] for m in imported}
    assert not {
        m
        for m in imported
        if m.startswith(("seed_restaurants.db", "seed_restaurants.loader"))
    }
