import re
from dataclasses import dataclass

from app.domain.errors import InvalidEmailError, InvalidPasswordError

MAX_EMAIL_LENGTH = 320
MIN_PASSWORD_LENGTH = 8
MAX_PASSWORD_LENGTH = 128

_EMAIL_PATTERN = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")

# 이 도메인으로 가입한 계정은 테스트 계정이다 (spec/features/place-taste-recommend.md).
# 마이그레이션 0004 도 같은 목록으로 기존 계정을 채운다
TEST_EMAIL_DOMAINS = frozenset({"example.com", "test.local", "tastile.local"})


@dataclass(frozen=True)
class User:
    id: int
    email: str | None  # None 이면 소셜 로그인 유저 (카카오는 이메일을 받지 않는다)
    password_hash: str | None  # None이면 합성 유저(로그인 불가)
    nickname: str | None = None
    is_test: bool = False


def normalize_email(raw: str) -> str:
    email = raw.strip().lower()
    if len(email) > MAX_EMAIL_LENGTH or not _EMAIL_PATTERN.match(email):
        raise InvalidEmailError("이메일 형식이 올바르지 않습니다.")
    return email


def is_test_email(email: str | None) -> bool:
    """도메인이 테스트 도메인과 정확히 같으면 True (하위 도메인은 아니다). 이메일 없는 카카오 계정은 False."""
    if email is None:
        return False
    return email.rsplit("@", 1)[-1].lower() in TEST_EMAIL_DOMAINS


def validate_password(raw: str) -> None:
    if not MIN_PASSWORD_LENGTH <= len(raw) <= MAX_PASSWORD_LENGTH:
        raise InvalidPasswordError(
            f"비밀번호는 {MIN_PASSWORD_LENGTH}~{MAX_PASSWORD_LENGTH}자여야 합니다."
        )
