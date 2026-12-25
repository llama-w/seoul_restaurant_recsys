from datetime import timedelta

from app.application.errors import InvalidCredentialsError, UserNotFoundError
from app.application.port_in.auth import TokenPair
from app.application.port_out.clock import ClockPort
from app.application.port_out.password_hasher import PasswordHasherPort
from app.application.port_out.refresh_token_repository import RefreshTokenRepositoryPort
from app.application.port_out.token_issuer import TokenIssuerPort
from app.application.port_out.user_repository import UserRepositoryPort
from app.domain.errors import InvalidEmailError
from app.domain.token import hash_refresh_token
from app.domain.user import normalize_email


class LoginService:
    def __init__(
        self,
        users: UserRepositoryPort,
        tokens: RefreshTokenRepositoryPort,
        hasher: PasswordHasherPort,
        issuer: TokenIssuerPort,
        clock: ClockPort,
        refresh_ttl: timedelta,
    ):
        self._users = users
        self._tokens = tokens
        self._hasher = hasher
        self._issuer = issuer
        self._clock = clock
        self._refresh_ttl = refresh_ttl

    async def execute(self, email: str, password: str) -> TokenPair:
        user = await self._find_user(email)
        # 이메일 없음, 합성 유저, 비밀번호 불일치는 구분되지 않는 같은 오류로 응답한다
        if user is None or user.password_hash is None:
            await self._hasher.dummy_verify(password)
            raise InvalidCredentialsError
        if not await self._hasher.verify(user.password_hash, password):
            raise InvalidCredentialsError

        now = self._clock.now()
        await self._tokens.delete_expired(user.id, now)
        access = self._issuer.issue_access_token(user.id)
        refresh = self._issuer.generate_refresh_token()
        try:
            await self._tokens.add(
                user.id, hash_refresh_token(refresh), now + self._refresh_ttl
            )
        except UserNotFoundError as error:
            raise InvalidCredentialsError from error
        return TokenPair(
            access_token=access.token,
            refresh_token=refresh,
            expires_in=access.expires_in,
        )

    async def _find_user(self, email: str):
        try:
            return await self._users.find_by_email(normalize_email(email))
        except InvalidEmailError:
            return None
