from dataclasses import replace
from datetime import UTC, datetime, timedelta

from app.application.errors import EmailTakenError, NicknameTakenError
from app.application.port_out.token_issuer import AccessToken
from app.domain.oauth import OAuthAttempt
from app.domain.token import RefreshToken
from app.domain.user import User
from app.domain.user_deletion import UserDeleted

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

    def _nickname_taken(self, nickname: str, except_id: int | None = None) -> bool:
        return any(
            u.nickname and u.nickname.casefold() == nickname.casefold()
            for u in self.users.values()
            if u.id != except_id
        )

    async def add(
        self, email: str, password_hash: str, nickname: str, is_test: bool = False
    ) -> User:
        if email in self.users:
            raise EmailTakenError(email)
        if self._nickname_taken(nickname):
            raise NicknameTakenError(nickname)
        user = User(
            id=self._next_id,
            email=email,
            password_hash=password_hash,
            nickname=nickname,
            is_test=is_test,
        )
        self._next_id += 1
        self.users[email] = user
        return user

    async def find_by_email(self, email: str) -> User | None:
        return self.users.get(email)

    async def find_by_id(self, user_id: int) -> User | None:
        return next((u for u in self.users.values() if u.id == user_id), None)

    async def find_by_ids(self, user_ids: list[int]) -> list[User]:
        return [u for u in self.users.values() if u.id in user_ids]

    async def update_nickname(self, user_id: int, nickname: str) -> None:
        if self._nickname_taken(nickname, except_id=user_id):
            raise NicknameTakenError(nickname)
        for key, user in self.users.items():
            if user.id == user_id:
                self.users[key] = replace(user, nickname=nickname)

    async def delete(self, user_id: int) -> bool:
        before = len(self.users)
        self.users = {k: u for k, u in self.users.items() if u.id != user_id}
        return len(self.users) < before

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

    async def delete_expired(self, user_id: int, now: datetime) -> None:
        self.tokens = {
            k: t
            for k, t in self.tokens.items()
            if not (t.user_id == user_id and t.expires_at <= now)
        }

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
    def __init__(self, taken_nicknames: set[str] | None = None):
        self.identities: dict[tuple[str, str], int] = {}
        self.nicknames: dict[int, str] = {}
        self.taken_nicknames = taken_nicknames or set()
        self._next_id = 100

    async def find_or_create_user(
        self, provider: str, provider_user_id: str, nickname: str
    ) -> int:
        key = (provider, provider_user_id)
        if key not in self.identities:
            if nickname in self.taken_nicknames:
                raise NicknameTakenError(nickname)
            self.taken_nicknames.add(nickname)
            self.identities[key] = self._next_id
            self.nicknames[self._next_id] = nickname
            self._next_id += 1
        return self.identities[key]

    async def has_provider(self, user_id: int, provider: str) -> bool:
        return any(
            owner == user_id and key[0] == provider
            for key, owner in self.identities.items()
        )


class FakeUserDeletionOutbox:
    def __init__(self):
        self.events: list[UserDeleted] = []

    async def add(self, event: UserDeleted) -> None:
        self.events.append(event)


class SequenceNicknames:
    """정해 둔 순서대로 닉네임을 내준다 (겹침 재시도 시험용)."""

    def __init__(self, *nicknames: str):
        self._nicknames = list(nicknames)
        self.calls = 0

    def __call__(self) -> str:
        self.calls += 1
        return self._nicknames.pop(0)


class FakeAppleClient:
    """Apple 대역. 서명 검증 대신 정해 둔 클레임을 돌려준다. *_error 를 주면 그 호출이 던진다."""

    def __init__(
        self,
        claims: dict | None = None,
        *,
        verify_error: Exception | None = None,
        exchange_error: Exception | None = None,
        revoke_error: Exception | None = None,
    ):
        self.configured = True
        self.claims = claims or {}
        self.verify_error = verify_error
        self.exchange_error = exchange_error
        self.revoke_error = revoke_error
        self.calls: list[str] = []
        self.revoked: list[str] = []

    async def verify_identity_token(self, token: str) -> dict:
        self.calls.append("verify")
        if self.verify_error:
            raise self.verify_error
        return self.claims

    async def exchange_code(self, code: str) -> str:
        self.calls.append("exchange")
        if self.exchange_error:
            raise self.exchange_error
        return f"refresh-of-{code}"

    async def revoke(self, refresh_token: str) -> None:
        self.calls.append("revoke")
        if self.revoke_error:
            raise self.revoke_error
        self.revoked.append(refresh_token)
