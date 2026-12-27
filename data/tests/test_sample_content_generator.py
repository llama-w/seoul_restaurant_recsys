"""샘플 콘텐츠 생성 규칙 (spec/features/data-sample-content.md 인수 조건 1~7). DB 없이 돈다."""

import re
from collections import Counter
from datetime import datetime, timedelta, timezone

from sample_content.generator import (
    DISTRICTS,
    END,
    START,
    Place,
    generate,
)

KST = timezone(timedelta(hours=9))
NICKNAME = re.compile(r"^[가-힣A-Za-z0-9]+( [가-힣A-Za-z0-9]+)*$")
CATEGORIES = [
    "KOREAN",
    "CAFE",
    "PUB",
    "CHICKEN",
    "SNACK",
    "JAPANESE",
    "WESTERN",
    "CHINESE",
    "FASTFOOD",
    "ASIAN",
    "ETC",
]


def places_for_all(per_district=60):
    """구마다 업종을 돌려 가며 음식점을 만든다. id는 전체에서 겹치지 않는다."""
    result = {}
    next_id = 1
    for d in DISTRICTS:
        result[d.name] = [
            Place(next_id + i, CATEGORIES[i % len(CATEGORIES)])
            for i in range(per_district)
        ]
        next_id += per_district
    return result


def make(users=100, lists=200, seed=7, places=None, taken=frozenset()):
    return generate(
        places or places_for_all(),
        users=users,
        lists=lists,
        seed=seed,
        taken_nicknames=taken,
    )


def test_same_seed_and_places_give_same_result():
    assert make() == make()


def test_different_seed_gives_different_result():
    assert make(seed=1) != make(seed=2)


def test_nicknames_follow_auth_rule_and_are_unique_ignoring_case():
    data = make(taken=frozenset({"배고픈 고양이 1"}))
    names = [u.nickname for u in data.users]
    assert len(data.users) == 100
    assert all(2 <= len(n) <= 12 and NICKNAME.match(n) for n in names)
    assert len({n.lower() for n in names}) == len(names)
    assert "배고픈 고양이 1" not in names


def test_list_names_fit_and_do_not_repeat_per_owner():
    data = make(users=10, lists=300)
    assert all(1 <= len(fl.name) <= 20 for fl in data.lists)
    per_owner = Counter((fl.owner, fl.name) for fl in data.lists)
    assert max(per_owner.values()) == 1


def test_every_user_owns_a_list_and_lists_spread_over_all_districts():
    data = make(users=100, lists=250)
    assert len(data.lists) == 250
    assert {fl.owner for fl in data.lists} == set(range(100))
    per_district = Counter(fl.district for fl in data.lists)
    assert set(per_district) == {d.name for d in DISTRICTS}
    assert max(per_district.values()) - min(per_district.values()) <= 1


def test_each_list_has_5_to_15_distinct_places_from_its_district():
    places = places_for_all()
    data = make(places=places)
    for fl in data.lists:
        ids = [item.restaurant_id for item in fl.items]
        assert 5 <= len(ids) <= 15
        assert len(set(ids)) == len(ids)
        assert set(ids) <= {p.id for p in places[fl.district]}


def test_likes_are_unique_and_never_by_owner():
    data = make()
    pairs = [(lk.list_index, lk.user) for lk in data.likes]
    assert len(set(pairs)) == len(pairs)
    assert all(data.lists[lk.list_index].owner != lk.user for lk in data.likes)


def test_likes_total_about_ten_per_list_and_skewed():
    data = make(users=100, lists=200)
    assert 1500 <= len(data.likes) <= 2100
    counts = sorted(Counter(lk.list_index for lk in data.likes).values(), reverse=True)
    assert counts[0] >= 3 * counts[len(counts) // 2]


def test_dates_stay_in_2026_and_follow_list_creation():
    data = make()
    assert START == datetime(2026, 1, 1, tzinfo=KST)
    assert END == datetime(2026, 12, 27, tzinfo=KST)
    for fl in data.lists:
        assert START <= fl.created_at < END - timedelta(days=1)
        assert data.users[fl.owner].created_at <= fl.created_at
        assert all(fl.created_at <= item.added_at < END for item in fl.items)
    for lk in data.likes:
        assert data.lists[lk.list_index].created_at <= lk.created_at < END
        assert data.users[lk.user].created_at <= lk.created_at
    for u in data.users:
        assert START <= u.created_at < END


def test_district_with_fewer_than_5_places_is_skipped_and_reported():
    places = places_for_all()
    small = DISTRICTS[0].name
    places[small] = places[small][:4]
    data = make(places=places)
    assert data.skipped_districts == [small]
    assert small not in {fl.district for fl in data.lists}
    assert len(data.lists) == 200


def test_theme_categories_are_used_when_district_has_enough():
    data = make()
    places = places_for_all()
    by_id = {p.id: p.category for ps in places.values() for p in ps}
    themed = [fl for fl in data.lists if fl.theme.categories]
    assert themed
    for fl in themed:
        assert all(by_id[i.restaurant_id] in fl.theme.categories for i in fl.items)
