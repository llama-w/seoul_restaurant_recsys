"""서버 로그아웃 (spec/features/auth-logout-session.md)."""

from app.application.port_out.clock import ClockPort
from app.application.port_out.refresh_token_repository import RefreshTokenRepositoryPort
from app.domain.token import hash_refresh_token


class LogoutService:
    def __init__(self, tokens: RefreshTokenRepositoryPort, clock: ClockPort):
        self._tokens = tokens
        self._clock = clock

    async def execute(self, refresh_token: str) -> None:
        now = self._clock.now()
        stored = await self._tokens.find_by_hash(hash_refresh_token(refresh_token))
        # 없음·만료·이미 폐기도 성공으로 답한다 (토큰이 있는지 알려 주지 않는다)
        if stored is not None and stored.is_usable(now):
            await self._tokens.revoke(stored.id, now)
