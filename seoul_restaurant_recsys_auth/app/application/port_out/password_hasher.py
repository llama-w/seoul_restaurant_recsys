from typing import Protocol


class PasswordHasherPort(Protocol):
    async def hash(self, password: str) -> str: ...

    async def verify(self, password_hash: str, password: str) -> bool: ...

    async def dummy_verify(self, password: str) -> None:
        """존재하지 않는 계정에도 같은 비용을 들여 응답 시간으로 계정 존재 여부가 드러나지 않게 한다."""
        ...
