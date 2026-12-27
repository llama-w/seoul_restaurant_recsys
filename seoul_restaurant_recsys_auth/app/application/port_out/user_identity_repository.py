from typing import Protocol


class UserIdentityRepositoryPort(Protocol):
    async def find_or_create_user(
        self, provider: str, provider_user_id: str, nickname: str
    ) -> int:
        """연결된 유저 id. 처음이면 이메일·비밀번호 없는 유저(닉네임 nickname)와 연결을 만든다
        (동시 호출에도 1명). 처음인데 닉네임이 겹치면 NicknameTakenError."""
        ...

    async def has_provider(self, user_id: int, provider: str) -> bool:
        """그 유저에게 provider 연결이 있는지."""
        ...
