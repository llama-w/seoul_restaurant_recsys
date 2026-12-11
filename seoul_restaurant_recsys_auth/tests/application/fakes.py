from dataclasses import replace
from datetime import UTC, datetime, timedelta

from app.application.errors import EmailTakenError
from app.application.port_out.token_issuer import AccessToken
from app.domain.oauth import OAuthAttempt
from app.domain.token import RefreshToken
from app.domain.user import User

NOW = datetime(2026, 10, 4, 12, 0, tzinfo=UTC)


class FakeClock:
    def __init__(self, now: datetime = NOW):
        self._now = now

    def now(self) -> datetime:
        return self._now

    def advance(self, delta: timedelta) -> None:
        self._now += delta


class FakeHasher:
    def __init__(self):
        self.hash_calls = 0
        self.dummy_calls = 0

    async def hash(self, password: str) -> str:
        self.hash_calls += 1
        return f"hashed:{password}"

    async def verify(self, password_hash: str, password: str) -> bool:
        return password_hash == f"hashed:{password}"

    async def dummy_verify(self, password: str) -> None:
        self.dummy_calls += 1


class FakeUserRepository:
    def __init__(self):
        self.users: dict[str, User] = {}
        self._next_id = 1

    async def add(self, email: str, password_hash: str) -> User:
        if email in self.users:
            raise EmailTakenError(email)
        user = User(id=self._next_id, email=email, password_hash=password_hash)
        self._next_id += 1
        self.users[email] = user
        return user

    async def find_by_email(self, email: str) -> User | None:
        return self.users.get(email)

    def add_synthetic(self, email: str) -> User:
        user = User(id=self._next_id, email=email, password_hash=None)
        self._next_id += 1
        self.users[email] = user
        return user


class FakeRefreshTokenRepository:
    def __init__(self):
        self.tokens: dict[str, RefreshToken] = {}
        self._next_id = 1

    async def add(self, user_id: int, token_hash: str, expires_at: datetime) -> None:
        self.tokens[token_hash] = RefreshToken(
            id=self._next_id,
            user_id=user_id,
            token_hash=token_hash,
            expires_at=expires_at,
            revoked_at=None,
        )
        self._next_id += 1

    async def find_by_hash(self, token_hash: str) -> RefreshToken | None:
        return self.tokens.get(token_hash)

    async def revoke(self, token_id: int, at: datetime) -> None:
        for key, token in self.tokens.items():
            if token.id == token_id:
                self.tokens[key] = RefreshToken(
                    id=token.id,
                    user_id=token.user_id,
                    token_hash=token.token_hash,
                    expires_at=token.expires_at,
                    revoked_at=at,
                )


class FakeTokenIssuer:
    def __init__(self):
        self._counter = 0

    def issue_access_token(self, user_id: int) -> AccessToken:
        return AccessToken(token=f"access-{user_id}", expires_in=900)

    def generate_refresh_token(self) -> str:
        self._counter += 1
        return f"refresh-{self._counter}"


class FakeKakaoClient:
    """카카오 대역. member_id 대신 error 를 주면 fetch_member_id 가 그 예외를 던진다."""

    def __init__(self, member_id: int = 4242, error: Exception | None = None):
        self.configured = True
        self.member_id = member_id
        self.error = error
        self.codes: list[str] = []

    def authorize_url(self, state: str) -> str:
        return f"https://kakao.test/oauth/authorize?state={state}"

    async def fetch_member_id(self, code: str) -> int:
        self.codes.append(code)
        if self.error:
            raise self.error
        return self.member_id


class FakeOAuthAttemptRepository:
    def __init__(self):
        self.rows: dict[str, OAuthAttempt] = {}

    async def add(self, state_hash: str, challenge: str, expires_at: datetime) -> None:
        self.rows[state_hash] = OAuthAttempt(
            state_hash, challenge, None, None, expires_at
        )

    async def delete_expired(self, now: datetime) -> None:
        self.rows = {k: v for k, v in self.rows.items() if v.expires_at > now}

    async def find_by_state_hash(self, state_hash: str) -> OAuthAttempt | None:
        return self.rows.get(state_hash)

    async def find_by_login_code_hash(self, code_hash: str) -> OAuthAttempt | None:
        return next(
            (r for r in self.rows.values() if r.login_code_hash == code_hash), None
        )

    async def issue_login_code(
        self, state_hash: str, code_hash: str, user_id: int, expires_at: datetime
    ) -> None:
        self.rows[state_hash] = replace(
            self.rows[state_hash],
            login_code_hash=code_hash,
            user_id=user_id,
            expires_at=expires_at,
        )

    async def delete(self, state_hash: str) -> None:
        self.rows.pop(state_hash, None)


class FakeUserIdentityRepository:
    def __init__(self):
        self.identities: dict[tuple[str, str], int] = {}
        self._next_id = 100

    async def find_or_create_user(self, provider: str, provider_user_id: str) -> int:
        key = (provider, provider_user_id)
        if key not in self.identities:
            self.identities[key] = self._next_id
            self._next_id += 1
        return self.identities[key]
