"""Apple 로그인 규칙 (spec/features/auth-apple-login.md). 프레임워크·DB 없이 호출할 수 있다."""

import hashlib
from collections.abc import Mapping
from dataclasses import dataclass
from datetime import datetime

from app.domain.errors import InvalidAppleTokenError

APPLE_PROVIDER = "apple"
APPLE_ISSUER = "https://appleid.apple.com"


@dataclass(frozen=True)
class AppleClaims:
    sub: str


def nonce_hash(nonce: str) -> str:
    return hashlib.sha256(nonce.encode()).hexdigest()


def check_claims(
    claims: Mapping[str, object], *, audience: str, nonce: str, now: datetime
) -> AppleClaims:
    """서명을 확인한 identityToken 의 iss·aud·exp·nonce 를 검사한다. sub 만 읽어 돌려준다."""
    expires_at = claims.get("exp")
    sub = claims.get("sub")
    if (
        claims.get("iss") != APPLE_ISSUER
        or claims.get("aud") != audience
        or type(expires_at) not in (int, float)
        or now.timestamp() >= expires_at
        or claims.get("nonce") != nonce_hash(nonce)
        or not isinstance(sub, str)
        or not sub
    ):
        raise InvalidAppleTokenError
    return AppleClaims(sub=sub)
