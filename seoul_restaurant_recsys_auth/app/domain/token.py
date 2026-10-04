import hashlib
from dataclasses import dataclass
from datetime import datetime


@dataclass(frozen=True)
class RefreshToken:
    id: int
    user_id: int
    token_hash: str
    expires_at: datetime
    revoked_at: datetime | None

    def is_usable(self, now: datetime) -> bool:
        return self.revoked_at is None and now < self.expires_at


def hash_refresh_token(raw: str) -> str:
    """DB에는 원문 대신 SHA-256 해시만 저장한다."""
    return hashlib.sha256(raw.encode()).hexdigest()
