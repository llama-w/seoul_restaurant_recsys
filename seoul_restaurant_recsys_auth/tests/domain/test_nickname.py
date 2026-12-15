import random

import pytest

from app.domain.errors import InvalidNicknameError
from app.domain.nickname import generate_nickname, normalize_nickname


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("  배고픈 고양이 27 ", "배고픈 고양이 27"),
        ("ab", "ab"),
        ("가" * 12, "가" * 12),
        ("Tasty Cat", "Tasty Cat"),
        # NFD(자모 분리)로 들어온 한글은 NFC 로 합친다
        ("가나", "가나"),
    ],
)
def test_valid_nickname_is_trimmed_and_nfc_normalized(raw, expected):
    assert normalize_nickname(raw) == expected


@pytest.mark.parametrize(
    "raw",
    [
        "가",  # 1자
        "가" * 13,  # 13자
        "   ",
        "",
        "고양이!",  # 특수문자
        "고양이😀",  # 이모지
        "고양이  27",  # 가운데 공백 두 칸
        "고양이\t27",  # 탭
        "ㄱㄴㄷ",  # 낱자모
        "a_b",
    ],
)
def test_invalid_nickname_is_rejected(raw):
    with pytest.raises(InvalidNicknameError):
        normalize_nickname(raw)


def test_generated_nickname_is_always_valid():
    rng = random.Random(0)
    for _ in range(2000):
        nickname = generate_nickname(rng)
        assert normalize_nickname(nickname) == nickname


def test_generated_nicknames_vary():
    rng = random.Random(1)
    assert len({generate_nickname(rng) for _ in range(100)}) > 90
