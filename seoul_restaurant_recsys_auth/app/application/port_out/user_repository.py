from typing import Protocol

from app.domain.user import User


class UserRepositoryPort(Protocol):
    async def add(self, email: str, password_hash: str) -> User:
        """이미 있는 이메일이면 EmailTakenError."""
        ...

    async def find_by_email(self, email: str) -> User | None: ...
