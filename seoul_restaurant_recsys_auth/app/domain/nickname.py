"""닉네임 규칙 (spec/features/user-onboarding.md "데이터")."""

import random
import re
import unicodedata

from app.domain.errors import InvalidNicknameError

MIN_NICKNAME_LENGTH = 2
MAX_NICKNAME_LENGTH = 12

# 완성형 한글·영문·숫자 낱말을 공백 한 칸으로 잇는다
_NICKNAME_PATTERN = re.compile(r"^[가-힣A-Za-z0-9]+( [가-힣A-Za-z0-9]+)*$")

_ADJECTIVES = (
    "배고픈", "졸린", "신난", "용감한", "느긋한", "다정한", "수줍은", "씩씩한",
    "똑똑한", "행복한", "엉뚱한", "부지런한", "포근한", "날쌘", "명랑한", "든든한",
    "상냥한", "재빠른", "튼튼한", "귀여운",
)  # fmt: skip
_ANIMALS = (
    "고양이", "강아지", "다람쥐", "판다", "수달", "펭귄", "여우", "토끼",
    "부엉이", "고래", "햄스터", "코알라", "너구리", "곰", "사자", "호랑이",
    "오리", "거북이", "기린", "알파카",
)  # fmt: skip
_MAX_NUMBER = 999


def normalize_nickname(raw: str) -> str:
    nickname = unicodedata.normalize("NFC", raw).strip()
    if not MIN_NICKNAME_LENGTH <= len(nickname) <= MAX_NICKNAME_LENGTH:
        raise InvalidNicknameError(
            f"닉네임은 {MIN_NICKNAME_LENGTH}~{MAX_NICKNAME_LENGTH}자여야 합니다."
        )
    if not _NICKNAME_PATTERN.match(nickname):
        raise InvalidNicknameError(
            "닉네임은 한글·영문·숫자와 사이 공백 한 칸만 쓸 수 있습니다."
        )
    return nickname


def generate_nickname(rng: random.Random | None = None) -> str:
    """'배고픈 고양이 27' 같은 자동 닉네임. 겹치면 호출한 쪽이 다시 뽑는다."""
    rng = rng or random.SystemRandom()
    number = rng.randint(1, _MAX_NUMBER)
    return f"{rng.choice(_ADJECTIVES)} {rng.choice(_ANIMALS)} {number}"
