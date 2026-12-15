from typing import Protocol


class KakaoClientPort(Protocol):
    configured: bool
    """REST API 키와 시크릿이 모두 있을 때만 True."""

    def authorize_url(self, state: str) -> str: ...

    async def fetch_member_id(self, code: str) -> int:
        """인가 코드를 토큰으로 바꾸고 회원번호만 읽는다. 실패하면 KakaoLoginFailedError."""
        ...
