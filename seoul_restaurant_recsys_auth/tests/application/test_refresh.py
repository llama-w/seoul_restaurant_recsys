from datetime import timedelta

import pytest

from app.application.errors import InvalidRefreshTokenError
from app.application.service.login import LoginService
from app.application.service.refresh import RefreshService
from app.application.service.signup import SignupService
from app.domain.token import hash_refresh_token
from tests.application.fakes import (
    NOW,
    FakeClock,
    FakeHasher,
    FakeRefreshTokenRepository,
    FakeTokenIssuer,
    FakeUserRepository,
)

TTL = timedelta(days=14)


@pytest.fixture
def clock():
    return FakeClock()


@pytest.fixture
def tokens():
    return FakeRefreshTokenRepository()


@pytest.fixture
async def session(tokens, clock):
    users, hasher, issuer = FakeUserRepository(), FakeHasher(), FakeTokenIssuer()
    await SignupService(users, hasher).execute("user@example.com", "password123")
    login = LoginService(users, tokens, hasher, issuer, clock, TTL)
    refresh = RefreshService(tokens, issuer, clock, TTL)
    pair = await login.execute("user@example.com", "password123")
    return refresh, pair


async def test_refresh_rotates_token_and_revokes_the_old_one(session, tokens):
    refresh, pair = session

    new_pair = await refresh.execute(pair.refresh_token)

    assert new_pair.refresh_token != pair.refresh_token
    assert new_pair.access_token == "access-1"
    assert tokens.tokens[hash_refresh_token(pair.refresh_token)].revoked_at == NOW
    new_stored = tokens.tokens[hash_refresh_token(new_pair.refresh_token)]
    assert new_stored.revoked_at is None
    assert new_stored.expires_at == NOW + TTL


async def test_reusing_a_rotated_token_is_rejected(session):
    refresh, pair = session
    await refresh.execute(pair.refresh_token)

    with pytest.raises(InvalidRefreshTokenError):
        await refresh.execute(pair.refresh_token)


async def test_unknown_token_is_rejected(session):
    refresh, _ = session

    with pytest.raises(InvalidRefreshTokenError):
        await refresh.execute("never-issued")


async def test_expired_token_is_rejected_including_the_boundary(session, clock):
    refresh, pair = session
    clock.advance(TTL)  # expires_at == now 는 만료

    with pytest.raises(InvalidRefreshTokenError):
        await refresh.execute(pair.refresh_token)


async def test_token_is_valid_just_before_expiry(session, clock):
    refresh, pair = session
    clock.advance(TTL - timedelta(seconds=1))

    new_pair = await refresh.execute(pair.refresh_token)

    assert new_pair.access_token == "access-1"


async def test_refresh_deletes_only_this_users_expired_tokens(session, tokens):
    refresh, pair = session  # 유저 1
    await tokens.add(1, "expired-mine", NOW - timedelta(seconds=1))
    await tokens.add(1, "expiring-now", NOW)
    await tokens.add(2, "expired-other", NOW - timedelta(days=1))

    new_pair = await refresh.execute(pair.refresh_token)

    assert set(tokens.tokens) == {
        hash_refresh_token(pair.refresh_token),  # 폐기됐지만 아직 만료 전
        hash_refresh_token(new_pair.refresh_token),
        "expired-other",
    }
