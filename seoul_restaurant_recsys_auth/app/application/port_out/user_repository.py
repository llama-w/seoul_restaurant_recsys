from typing import Protocol

from app.domain.user import User


class UserRepositoryPort(Protocol):
    async def add(
        self, email: str, password_hash: str, nickname: str, is_test: bool = False
    ) -> User:
        """이미 있는 이메일이면 EmailTakenError, 닉네임(대소문자 무시)이 겹치면 NicknameTakenError."""
        ...

    async def find_by_email(self, email: str) -> User | None: ...

    async def find_by_id(self, user_id: int) -> User | None: ...

    async def find_by_ids(self, user_ids: list[int]) -> list[User]:
        """있는 유저만. 순서는 정하지 않는다."""
        ...

    async def update_nickname(self, user_id: int, nickname: str) -> None:
        """다른 유저와 닉네임(대소문자 무시)이 겹치면 NicknameTakenError."""
        ...
