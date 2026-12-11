import pytest

from semas.mapping import category_for, is_excluded


@pytest.mark.parametrize(
    ("small_code", "expected"),
    [
        ("I20101", "KOREAN"),
        ("I20199", "KOREAN"),
        ("I20201", "CHINESE"),
        ("I20202", "CHINESE"),
        ("I20301", "JAPANESE"),
        ("I20401", "WESTERN"),
        ("I21003", "WESTERN"),  # 피자
        ("I21007", "SNACK"),
        ("I21002", "SNACK"),  # 떡/한과
        ("I21006", "CHICKEN"),
        ("I21004", "FASTFOOD"),  # 버거
        ("I21005", "FASTFOOD"),
        ("I21201", "CAFE"),
        ("I21001", "CAFE"),  # 빵/도넛
        ("I21008", "CAFE"),  # 아이스크림/빙수
        ("I21104", "PUB"),
        ("I20501", "ASIAN"),
        ("I20599", "ASIAN"),
        ("I20601", "ETC"),
        ("I20702", "ETC"),
        ("I21099", "ETC"),
    ],
)
def test_maps_small_category_codes(small_code, expected):
    assert category_for(small_code) == expected


@pytest.mark.parametrize("small_code", ["I29999", "G21503", "", "I2"])
def test_returns_none_for_unknown_codes(small_code):
    assert category_for(small_code) is None


@pytest.mark.parametrize("small_code", ["I21101", "I21102", "I20701"])
def test_entertainment_bars_and_cafeterias_are_excluded(small_code):
    # spec/features/user-onboarding.md "추천에서 빼는 업종"
    assert is_excluded(small_code)


@pytest.mark.parametrize("small_code", ["I21103", "I21104", "I20702", "I20101", ""])
def test_other_codes_are_not_excluded(small_code):
    assert not is_excluded(small_code)
