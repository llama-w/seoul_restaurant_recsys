"""카카오 로그인 규칙 (spec/features/auth-kakao-login.md). 프레임워크·DB 없이 호출할 수 있다."""

import base64
import hashlib
import hmac
import re
import secrets
from dataclasses import dataclass
from datetime import datetime, timedelta
from urllib.parse import urlencode

STATE_TTL = timedelta(minutes=10)
LOGIN_CODE_TTL = timedelta(seconds=60)
KAKAO_PROVIDER = "kakao"

# SHA-256(32바이트)의 base64url(패딩 없음)은 항상 43자
_CHALLENGE_PATTERN = re.compile(r"^[A-Za-z0-9_-]{43}$")


@dataclass(frozen=True)
class OAuthAttempt:
    state_hash: str
    challenge: str
    login_code_hash: str | None
    user_id: int | None
    expires_at: datetime

    def state_usable(self, now: datetime) -> bool:
        """state 는 loginCode 를 발급하기 전, 만료 전에 한 번만 쓸 수 있다."""
        return self.login_code_hash is None and now < self.expires_at

    def login_code_usable(self, now: datetime) -> bool:
        return (
            self.login_code_hash is not None
            and self.user_id is not None
            and now < self.expires_at
        )


def challenge_of(verifier: str) -> str:
    digest = hashlib.sha256(verifier.encode()).digest()
    return base64.urlsafe_b64encode(digest).rstrip(b"=").decode()


def is_valid_challenge(challenge: str) -> bool:
    return bool(_CHALLENGE_PATTERN.match(challenge))


def verifier_matches(verifier: str, challenge: str) -> bool:
    return hmac.compare_digest(challenge_of(verifier), challenge)


def hash_secret(raw: str) -> str:
    """state·loginCode 는 DB에 원문 대신 SHA-256 해시만 저장한다."""
    return hashlib.sha256(raw.encode()).hexdigest()


def new_opaque_token() -> str:
    return secrets.token_urlsafe(32)


def parse_member_id(body: object) -> int | None:
    """카카오 /v2/user/me 응답에서 회원번호만 읽는다. 다른 필드(닉네임·이메일)는 보지 않는다."""
    if not isinstance(body, dict):
        return None
    member_id = body.get("id")
    if type(member_id) is not int or member_id <= 0:
        return None
    return member_id


APP_CALLBACK_URL = "tastile://auth/kakao"
CANCELLED = "AUTH_KAKAO_CANCELLED"
FAILED = "AUTH_KAKAO_FAILED"


def app_redirect_url(*, code: str | None = None, error: str | None = None) -> str:
    """앱으로 돌아갈 주소. 성공이면 loginCode, 아니면 오류 코드 하나만 싣는다."""
    params = {"code": code} if code else {"error": error or FAILED}
    return f"{APP_CALLBACK_URL}?{urlencode(params)}"


def callback_error_code(kakao_error: str) -> str:
    return CANCELLED if kakao_error == "access_denied" else FAILED
