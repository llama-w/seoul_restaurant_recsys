"""Apple 로그인 (spec/features/auth-apple-login.md): identityToken 검증 → 토큰 발급."""

from datetime import timedelta

from app.application.errors import AppleUnavailableError, UserNotFoundError
from app.application.port_in.auth import TokenPair
from app.application.port_out.apple_client import AppleClientPort
from app.application.port_out.clock import ClockPort
from app.application.port_out.refresh_token_repository import RefreshTokenRepositoryPort
from app.application.port_out.token_issuer import TokenIssuerPort
from app.application.port_out.user_identity_repository import (
    UserIdentityRepositoryPort,
)
from app.application.service.nickname import NicknameGenerator, with_generated_nickname
from app.domain.apple import APPLE_PROVIDER, check_claims
from app.domain.errors import InvalidAppleTokenError
from app.domain.nickname import generate_nickname
from app.domain.token import hash_refresh_token


class AppleLoginService:
    def __init__(
        self,
        apple: AppleClientPort,
        identities: UserIdentityRepositoryPort,
        tokens: RefreshTokenRepositoryPort,
        issuer: TokenIssuerPort,
        clock: ClockPort,
        refresh_ttl: timedelta,
        bundle_id: str,
        nicknames: NicknameGenerator = generate_nickname,
    ):
        self._apple = apple
        self._identities = identities
        self._tokens = tokens
        self._issuer = issuer
        self._clock = clock
        self._refresh_ttl = refresh_ttl
        self._bundle_id = bundle_id
        self._nicknames = nicknames

    async def execute(self, identity_token: str, nonce: str) -> TokenPair:
        if not self._apple.configured:
            raise AppleUnavailableError("not configured")
        claims = check_claims(
            await self._apple.verify_identity_token(identity_token),
            audience=self._bundle_id,
            nonce=nonce,
            now=self._clock.now(),
        )
        user_id = await with_generated_nickname(
            self._nicknames,
            lambda nickname: self._identities.find_or_create_user(
                APPLE_PROVIDER, claims.sub, nickname
            ),
        )
        return await self._issue_tokens(user_id)

    async def _issue_tokens(self, user_id: int) -> TokenPair:
        now = self._clock.now()
        await self._tokens.delete_expired(user_id, now)
        access = self._issuer.issue_access_token(user_id)
        refresh = self._issuer.generate_refresh_token()
        try:
            await self._tokens.add(
                user_id, hash_refresh_token(refresh), now + self._refresh_ttl
            )
        except UserNotFoundError as error:  # 그 사이에 탈퇴했다
            raise InvalidAppleTokenError from error
        return TokenPair(
            access_token=access.token,
            refresh_token=refresh,
            expires_in=access.expires_in,
        )
