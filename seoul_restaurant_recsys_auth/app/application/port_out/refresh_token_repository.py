from datetime import datetime
from typing import Protocol

from app.domain.token import RefreshToken


class RefreshTokenRepositoryPort(Protocol):
    async def add(self, user_id: int, token_hash: str, expires_at: datetime) -> None:
        """그 사이 유저가 탈퇴했으면 UserNotFoundError."""
        ...

    async def find_by_hash(self, token_hash: str) -> RefreshToken | None:
        """동시 갱신을 직렬화하기 위해 구현체는 행을 잠근다."""
        ...

    async def revoke(self, token_id: int, at: datetime) -> None: ...

    async def delete_expired(self, user_id: int, now: datetime) -> None:
        """그 유저의 만료된(expires_at <= now) 행만 지운다."""
        ...
