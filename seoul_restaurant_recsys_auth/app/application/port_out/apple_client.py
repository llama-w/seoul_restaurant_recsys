from collections.abc import Mapping
from typing import Protocol


class AppleClientPort(Protocol):
    configured: bool
    """팀 ID, 키 ID, 개인키가 모두 있을 때만 True."""

    async def verify_identity_token(self, token: str) -> Mapping[str, object]:
        """서명만 확인하고 클레임을 돌려준다. 서명·kid 가 틀리면 InvalidAppleTokenError,
        공개키를 못 받으면 AppleUnavailableError."""
        ...

    async def exchange_code(self, code: str) -> str:
        """authorizationCode 를 refresh token 으로 바꾼다. invalid_grant 면 InvalidAppleCodeError,
        그 밖의 실패는 AppleUnavailableError."""
        ...

    async def revoke(self, refresh_token: str) -> None:
        """실패하면 AppleUnavailableError."""
        ...
