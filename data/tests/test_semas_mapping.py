import pytest

from semas.mapping import category_for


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
        ("I21101", "PUB"),
        ("I21104", "PUB"),
        ("I20501", "ASIAN"),
        ("I20599", "ASIAN"),
        ("I20601", "ETC"),
        ("I20701", "ETC"),
        ("I20702", "ETC"),
        ("I21099", "ETC"),
    ],
)
def test_maps_small_category_codes(small_code, expected):
    assert category_for(small_code) == expected


@pytest.mark.parametrize("small_code", ["I29999", "G21503", "", "I2"])
def test_returns_none_for_unknown_codes(small_code):
    assert category_for(small_code) is None
