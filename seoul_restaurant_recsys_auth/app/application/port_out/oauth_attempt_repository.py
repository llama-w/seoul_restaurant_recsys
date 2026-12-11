from datetime import datetime
from typing import Protocol

from app.domain.oauth import OAuthAttempt


class OAuthAttemptRepositoryPort(Protocol):
    async def add(
        self, state_hash: str, challenge: str, expires_at: datetime
    ) -> None: ...

    async def delete_expired(self, now: datetime) -> None: ...

    async def find_by_state_hash(self, state_hash: str) -> OAuthAttempt | None:
        """같은 state 로 동시에 들어와도 하나만 통과하도록 구현체는 행을 잠근다."""
        ...

    async def find_by_login_code_hash(self, code_hash: str) -> OAuthAttempt | None:
        """같은 loginCode 로 동시에 교환해도 하나만 통과하도록 구현체는 행을 잠근다."""
        ...

    async def issue_login_code(
        self, state_hash: str, code_hash: str, user_id: int, expires_at: datetime
    ) -> None: ...

    async def delete(self, state_hash: str) -> None: ...
