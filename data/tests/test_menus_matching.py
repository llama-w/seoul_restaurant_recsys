from menus.matching import Store, gu_of, match
from menus.reader import MenuRestaurant


def menu_of(id, name, branch="", gu="종로구"):
    return MenuRestaurant(id=id, name=name, branch=branch, gu=gu, menus=[])


def test_attaches_only_when_one_store_has_the_same_gu_and_name():
    result = match(
        [menu_of("a", "통영굴밥"), menu_of("b", "대성집"), menu_of("c", "없는집")],
        [
            Store(1, "통영굴밥", "종로구"),
            Store(2, "대성집", "종로구"),
            Store(3, "대성집", "종로구"),
        ],
    )

    assert result.matched == {"a": 1}
    assert (result.ambiguous, result.not_found) == (1, 1)


def test_two_menu_restaurants_on_one_store_attach_neither():
    result = match(
        [menu_of("a", "통영굴밥"), menu_of("b", "통영굴밥(본점)")],
        [Store(1, "통영굴밥", "종로구")],
    )

    assert result.matched == {}
    assert result.ambiguous == 2


def test_branch_suffix_spacing_and_case_do_not_matter_but_gu_does():
    result = match(
        [
            menu_of("a", "스타벅스", "문정로데오점", gu="송파구"),
            menu_of("b", "Cafe A", gu="송파구"),
            menu_of("c", "스타벅스", "문정로데오점", gu="강남구"),
        ],
        [Store(1, "스타벅스 문정로데오", "송파구"), Store(2, "CAFE-A", "송파구")],
    )

    assert result.matched == {"a": 1, "b": 2}
    assert result.not_found == 1


def test_same_brand_with_another_branch_is_ambiguous():
    result = match(
        [menu_of("a", "스타벅스", "시청점")], [Store(1, "스타벅스 종각", "종로구")]
    )

    assert (result.matched, result.ambiguous, result.not_found) == ({}, 1, 0)


def test_names_without_letters_or_gu_do_not_match():
    result = match(
        [menu_of("a", "!!!"), menu_of("b", "통영굴밥", gu=None)],
        [Store(1, "???", "종로구"), Store(2, "통영굴밥", None)],
    )

    assert (result.matched, result.not_found) == ({}, 2)


def test_gu_uses_road_then_jibun_address_and_only_in_seoul():
    assert gu_of("서울특별시 종로구 종로 1", "서울특별시 중구 1") == "종로구"
    assert gu_of(None, "서울특별시 중구 무교동 1") == "중구"
    assert gu_of("인천광역시 중구 신포로 1", None) is None
    assert gu_of(None, None) is None
