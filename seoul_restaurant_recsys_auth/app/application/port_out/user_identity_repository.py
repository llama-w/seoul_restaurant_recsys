from typing import Protocol


class UserIdentityRepositoryPort(Protocol):
    async def find_or_create_user(self, provider: str, provider_user_id: str) -> int:
        """연결된 유저 id. 처음이면 이메일·비밀번호 없는 유저와 연결을 만든다 (동시 호출에도 1명)."""
        ...
