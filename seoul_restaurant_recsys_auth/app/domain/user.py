import re
from dataclasses import dataclass

from app.domain.errors import InvalidEmailError, InvalidPasswordError

MAX_EMAIL_LENGTH = 320
MIN_PASSWORD_LENGTH = 8
MAX_PASSWORD_LENGTH = 128

_EMAIL_PATTERN = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


@dataclass(frozen=True)
class User:
    id: int
    email: str | None  # None 이면 소셜 로그인 유저 (카카오는 이메일을 받지 않는다)
    password_hash: str | None  # None이면 합성 유저(로그인 불가)
    nickname: str | None = None


def normalize_email(raw: str) -> str:
    email = raw.strip().lower()
    if len(email) > MAX_EMAIL_LENGTH or not _EMAIL_PATTERN.match(email):
        raise InvalidEmailError("이메일 형식이 올바르지 않습니다.")
    return email


def validate_password(raw: str) -> None:
    if not MIN_PASSWORD_LENGTH <= len(raw) <= MAX_PASSWORD_LENGTH:
        raise InvalidPasswordError(
            f"비밀번호는 {MIN_PASSWORD_LENGTH}~{MAX_PASSWORD_LENGTH}자여야 합니다."
        )
