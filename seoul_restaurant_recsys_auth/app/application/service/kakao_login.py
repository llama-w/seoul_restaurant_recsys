"""카카오 로그인 (spec/features/auth-kakao-login.md): start → callback → token."""

import logging
from datetime import timedelta

from app.application.errors import (
    InvalidChallengeError,
    InvalidKakaoCodeError,
    InvalidKakaoStateError,
    KakaoLoginFailedError,
    KakaoNotConfiguredError,
    UserNotFoundError,
)
from app.application.port_in.auth import TokenPair
from app.application.port_out.clock import ClockPort
from app.application.port_out.kakao_client import KakaoClientPort
from app.application.port_out.oauth_attempt_repository import (
    OAuthAttemptRepositoryPort,
)
from app.application.port_out.refresh_token_repository import RefreshTokenRepositoryPort
from app.application.port_out.token_issuer import TokenIssuerPort
from app.application.port_out.user_identity_repository import (
    UserIdentityRepositoryPort,
)
from app.application.service.nickname import NicknameGenerator, with_generated_nickname
from app.domain.nickname import generate_nickname
from app.domain.oauth import (
    KAKAO_PROVIDER,
    LOGIN_CODE_TTL,
    STATE_TTL,
    app_redirect_url,
    callback_error_code,
    hash_secret,
    is_valid_challenge,
    new_opaque_token,
    verifier_matches,
)
from app.domain.token import hash_refresh_token

logger = logging.getLogger(__name__)


class KakaoStartService:
    def __init__(
        self,
        kakao: KakaoClientPort,
        attempts: OAuthAttemptRepositoryPort,
        clock: ClockPort,
    ):
        self._kakao = kakao
        self._attempts = attempts
        self._clock = clock

    async def execute(self, challenge: str) -> str:
        if not self._kakao.configured:
            raise KakaoNotConfiguredError
        if not is_valid_challenge(challenge):
            raise InvalidChallengeError
        now = self._clock.now()
        await self._attempts.delete_expired(now)
        state = new_opaque_token()
        await self._attempts.add(hash_secret(state), challenge, now + STATE_TTL)
        return self._kakao.authorize_url(state)


class KakaoCallbackService:
    def __init__(
        self,
        kakao: KakaoClientPort,
        attempts: OAuthAttemptRepositoryPort,
        identities: UserIdentityRepositoryPort,
        clock: ClockPort,
        nicknames: NicknameGenerator = generate_nickname,
    ):
        self._kakao = kakao
        self._attempts = attempts
        self._identities = identities
        self._clock = clock
        self._nicknames = nicknames

    async def execute(
        self, code: str | None, state: str | None, error: str | None
    ) -> str:
        state_hash = await self._claim_state(state)
        if error or not code:
            await self._attempts.delete(state_hash)
            return app_redirect_url(error=callback_error_code(error or ""))
        try:
            member_id = await self._kakao.fetch_member_id(code)
        except KakaoLoginFailedError as failure:
            logger.warning("kakao login failed", extra={"reason": str(failure)})
            await self._attempts.delete(state_hash)
            return app_redirect_url()

        user_id = await with_generated_nickname(
            self._nicknames,
            lambda nickname: self._identities.find_or_create_user(
                KAKAO_PROVIDER, str(member_id), nickname
            ),
        )
        login_code = new_opaque_token()
        await self._attempts.issue_login_code(
            state_hash,
            hash_secret(login_code),
            user_id,
            self._clock.now() + LOGIN_CODE_TTL,
        )
        return app_redirect_url(code=login_code)

    async def _claim_state(self, state: str | None) -> str:
        """없음·만료·재사용이면 카카오를 부르기 전에 끊는다."""
        if not state:
            raise InvalidKakaoStateError
        state_hash = hash_secret(state)
        attempt = await self._attempts.find_by_state_hash(state_hash)
        if attempt is None or not attempt.state_usable(self._clock.now()):
            raise InvalidKakaoStateError
        return state_hash


class KakaoTokenService:
    def __init__(
        self,
        attempts: OAuthAttemptRepositoryPort,
        tokens: RefreshTokenRepositoryPort,
        issuer: TokenIssuerPort,
        clock: ClockPort,
        refresh_ttl: timedelta,
    ):
        self._attempts = attempts
        self._tokens = tokens
        self._issuer = issuer
        self._clock = clock
        self._refresh_ttl = refresh_ttl

    async def execute(self, code: str, verifier: str) -> TokenPair:
        now = self._clock.now()
        attempt = await self._attempts.find_by_login_code_hash(hash_secret(code))
        # 틀림·만료·재사용·verifier 불일치는 구분되지 않는 같은 오류
        if (
            attempt is None
            or not attempt.login_code_usable(now)
            or not verifier_matches(verifier, attempt.challenge)
        ):
            raise InvalidKakaoCodeError
        await self._attempts.delete(attempt.state_hash)
        await self._tokens.delete_expired(attempt.user_id, now)

        access = self._issuer.issue_access_token(attempt.user_id)
        refresh = self._issuer.generate_refresh_token()
        try:
            await self._tokens.add(
                attempt.user_id, hash_refresh_token(refresh), now + self._refresh_ttl
            )
        except UserNotFoundError as error:
            raise InvalidKakaoCodeError from error
        return TokenPair(
            access_token=access.token,
            refresh_token=refresh,
            expires_in=access.expires_in,
        )
