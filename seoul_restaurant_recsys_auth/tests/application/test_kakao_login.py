from datetime import timedelta
from urllib.parse import parse_qs, urlsplit

import pytest

from app.application.errors import (
    InvalidChallengeError,
    InvalidKakaoCodeError,
    InvalidKakaoStateError,
    KakaoLoginFailedError,
    KakaoNotConfiguredError,
)
from app.application.service.kakao_login import (
    KakaoCallbackService,
    KakaoStartService,
    KakaoTokenService,
)
from app.domain.oauth import (
    KAKAO_PROVIDER,
    LOGIN_CODE_TTL,
    STATE_TTL,
    challenge_of,
    hash_secret,
)
from app.domain.token import hash_refresh_token
from tests.application.fakes import (
    NOW,
    FakeClock,
    FakeKakaoClient,
    FakeOAuthAttemptRepository,
    FakeRefreshTokenRepository,
    FakeTokenIssuer,
    FakeUserIdentityRepository,
)

VERIFIER = "v" * 43
CHALLENGE = challenge_of(VERIFIER)


class World:
    def __init__(self, kakao: FakeKakaoClient | None = None):
        self.clock = FakeClock()
        self.kakao = kakao or FakeKakaoClient()
        self.attempts = FakeOAuthAttemptRepository()
        self.identities = FakeUserIdentityRepository()
        self.tokens = FakeRefreshTokenRepository()
        self.start = KakaoStartService(self.kakao, self.attempts, self.clock)
        self.callback = KakaoCallbackService(
            self.kakao, self.attempts, self.identities, self.clock
        )
        self.token = KakaoTokenService(
            self.attempts,
            self.tokens,
            FakeTokenIssuer(),
            self.clock,
            timedelta(days=14),
        )

    async def state(self) -> str:
        url = await self.start.execute(CHALLENGE)
        return query(url)["state"]

    async def login_code(self, kakao_code="kakao-code") -> str:
        url = await self.callback.execute(
            code=kakao_code, state=await self.state(), error=None
        )
        return query(url)["code"]


def query(url: str) -> dict[str, str]:
    return {k: v[0] for k, v in parse_qs(urlsplit(url).query).items()}


def app_error(url: str) -> str:
    assert url.startswith("tastile://auth/kakao?")
    return query(url)["error"]


# ---- start


async def test_start_stores_only_state_hash_and_redirects_to_kakao_with_state():
    world = World()

    url = await world.start.execute(CHALLENGE)

    state = query(url)["state"]
    [row] = world.attempts.rows.values()
    assert row.state_hash == hash_secret(state) != state
    assert row.challenge == CHALLENGE
    assert row.expires_at == NOW + STATE_TTL
    assert (row.login_code_hash, row.user_id) == (None, None)


async def test_start_deletes_expired_attempts():
    world = World()
    await world.state()
    world.clock.advance(STATE_TTL)

    await world.state()

    assert len(world.attempts.rows) == 1


async def test_start_without_kakao_keys_is_not_configured():
    world = World()
    world.kakao.configured = False

    with pytest.raises(KakaoNotConfiguredError):
        await world.start.execute(CHALLENGE)
    assert world.attempts.rows == {}


@pytest.mark.parametrize("challenge", ["", "short", CHALLENGE + "x", "=" * 43])
async def test_start_rejects_malformed_challenge(challenge):
    world = World()

    with pytest.raises(InvalidChallengeError):
        await world.start.execute(challenge)
    assert world.attempts.rows == {}


# ---- callback


async def test_callback_finds_user_and_redirects_to_app_with_login_code():
    world = World(FakeKakaoClient(member_id=777))
    state = await world.state()

    url = await world.callback.execute(code="kakao-code", state=state, error=None)

    assert url.startswith("tastile://auth/kakao?code=")
    login_code = query(url)["code"]
    row = world.attempts.rows[hash_secret(state)]
    assert row.login_code_hash == hash_secret(login_code) != login_code
    assert row.user_id == world.identities.identities[(KAKAO_PROVIDER, "777")]
    assert row.expires_at == NOW + LOGIN_CODE_TTL
    assert world.kakao.codes == ["kakao-code"]


@pytest.mark.parametrize("reason", ["missing", "unknown", "expired", "reused"])
async def test_invalid_state_is_rejected_without_calling_kakao(reason):
    world = World()
    state = await world.state()
    if reason == "missing":
        state = None
    elif reason == "unknown":
        state = "not-issued"
    elif reason == "expired":
        world.clock.advance(STATE_TTL)
    else:
        await world.callback.execute(code="first", state=state, error=None)
        world.kakao.codes.clear()

    with pytest.raises(InvalidKakaoStateError):
        await world.callback.execute(code="kakao-code", state=state, error=None)
    assert world.kakao.codes == []


async def test_access_denied_redirects_cancelled_and_burns_state():
    world = World()
    state = await world.state()

    url = await world.callback.execute(code=None, state=state, error="access_denied")

    assert app_error(url) == "AUTH_KAKAO_CANCELLED"
    assert world.kakao.codes == []
    assert world.attempts.rows == {}
    assert world.identities.identities == {}


@pytest.mark.parametrize(
    "code, error",
    [(None, "server_error"), (None, None), ("", None)],
)
async def test_other_kakao_errors_or_missing_code_redirect_failed(code, error):
    world = World()
    state = await world.state()

    url = await world.callback.execute(code=code, state=state, error=error)

    assert app_error(url) == "AUTH_KAKAO_FAILED"
    assert world.attempts.rows == {}
    assert world.identities.identities == {}


async def test_kakao_failure_redirects_failed_without_creating_user():
    world = World(FakeKakaoClient(error=KakaoLoginFailedError("timeout")))
    state = await world.state()

    url = await world.callback.execute(code="kakao-code", state=state, error=None)

    assert app_error(url) == "AUTH_KAKAO_FAILED"
    assert world.identities.identities == {}
    assert world.attempts.rows == {}  # state 는 다시 쓸 수 없다


async def test_same_member_logs_in_as_same_user():
    world = World(FakeKakaoClient(member_id=777))

    await world.login_code()
    await world.login_code()

    assert len(world.identities.identities) == 1


# ---- token


async def test_token_exchanges_login_code_once_for_token_pair():
    world = World(FakeKakaoClient(member_id=777))
    login_code = await world.login_code()
    user_id = world.identities.identities[(KAKAO_PROVIDER, "777")]

    pair = await world.token.execute(login_code, VERIFIER)

    assert pair.access_token == f"access-{user_id}"
    stored = world.tokens.tokens[hash_refresh_token(pair.refresh_token)]
    assert stored.user_id == user_id
    assert stored.expires_at == NOW + timedelta(days=14)
    assert world.attempts.rows == {}
    with pytest.raises(InvalidKakaoCodeError):
        await world.token.execute(login_code, VERIFIER)


async def test_token_rejects_wrong_code_expired_code_and_wrong_verifier():
    world = World()
    login_code = await world.login_code()

    with pytest.raises(InvalidKakaoCodeError):
        await world.token.execute("wrong", VERIFIER)
    with pytest.raises(InvalidKakaoCodeError):
        await world.token.execute(login_code, "w" * 43)

    world.clock.advance(LOGIN_CODE_TTL)
    with pytest.raises(InvalidKakaoCodeError):
        await world.token.execute(login_code, VERIFIER)
    assert world.tokens.tokens == {}


async def test_state_cannot_be_used_as_login_code():
    world = World()
    state = await world.state()

    with pytest.raises(InvalidKakaoCodeError):
        await world.token.execute(state, VERIFIER)


async def test_token_deletes_only_this_users_expired_refresh_tokens():
    world = World(FakeKakaoClient(member_id=777))
    login_code = await world.login_code()
    user_id = world.identities.identities[(KAKAO_PROVIDER, "777")]
    await world.tokens.add(user_id, "expired-mine", NOW - timedelta(seconds=1))
    await world.tokens.add(user_id + 1, "expired-other", NOW - timedelta(seconds=1))

    pair = await world.token.execute(login_code, VERIFIER)

    assert set(world.tokens.tokens) == {
        "expired-other",
        hash_refresh_token(pair.refresh_token),
    }
