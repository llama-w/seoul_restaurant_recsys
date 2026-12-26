from datetime import timedelta

from app.application.errors import InvalidRefreshTokenError, UserNotFoundError
from app.application.port_in.auth import TokenPair
from app.application.port_out.clock import ClockPort
from app.application.port_out.refresh_token_repository import RefreshTokenRepositoryPort
from app.application.port_out.token_issuer import TokenIssuerPort
from app.domain.token import hash_refresh_token


class RefreshService:
    def __init__(
        self,
        tokens: RefreshTokenRepositoryPort,
        issuer: TokenIssuerPort,
        clock: ClockPort,
        refresh_ttl: timedelta,
    ):
        self._tokens = tokens
        self._issuer = issuer
        self._clock = clock
        self._refresh_ttl = refresh_ttl

    async def execute(self, refresh_token: str) -> TokenPair:
        now = self._clock.now()
        stored = await self._tokens.find_by_hash(hash_refresh_token(refresh_token))
        if stored is None or not stored.is_usable(now):
            raise InvalidRefreshTokenError

        await self._tokens.revoke(stored.id, now)
        await self._tokens.delete_expired(stored.user_id, now)
        access = self._issuer.issue_access_token(stored.user_id)
        new_refresh = self._issuer.generate_refresh_token()
        try:
            await self._tokens.add(
                stored.user_id, hash_refresh_token(new_refresh), now + self._refresh_ttl
            )
        except UserNotFoundError as error:
            raise InvalidRefreshTokenError from error
        return TokenPair(
            access_token=access.token,
            refresh_token=new_refresh,
            expires_in=access.expires_in,
        )
