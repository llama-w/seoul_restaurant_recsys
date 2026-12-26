"""서버 로그아웃 (spec/features/auth-logout-session.md)."""

from datetime import timedelta

import pytest

from app.application.errors import InvalidRefreshTokenError
from app.application.service.logout import LogoutService
from app.application.service.refresh import RefreshService
from app.domain.token import hash_refresh_token
from tests.application.fakes import (
    NOW,
    FakeClock,
    FakeRefreshTokenRepository,
    FakeTokenIssuer,
)

TTL = timedelta(days=14)


@pytest.fixture
def clock():
    return FakeClock()


@pytest.fixture
async def tokens():
    tokens = FakeRefreshTokenRepository()
    for raw in ("phone", "tablet"):
        await tokens.add(1, hash_refresh_token(raw), NOW + TTL)
    return tokens


async def test_logged_out_token_cannot_refresh_and_other_device_still_can(
    tokens, clock
):
    refresh = RefreshService(tokens, FakeTokenIssuer(), clock, TTL)

    await LogoutService(tokens, clock).execute("phone")

    with pytest.raises(InvalidRefreshTokenError):
        await refresh.execute("phone")
    assert (await refresh.execute("tablet")).refresh_token


async def test_unknown_token_is_ignored(tokens, clock):
    await LogoutService(tokens, clock).execute("nope")

    assert all(t.revoked_at is None for t in tokens.tokens.values())


async def test_already_revoked_token_keeps_its_time(tokens, clock):
    logout = LogoutService(tokens, clock)
    await logout.execute("phone")
    clock.advance(timedelta(hours=1))

    await logout.execute("phone")

    assert tokens.tokens[hash_refresh_token("phone")].revoked_at == NOW


async def test_expired_token_is_left_as_it_was(tokens, clock):
    clock.advance(TTL + timedelta(seconds=1))

    await LogoutService(tokens, clock).execute("phone")

    assert tokens.tokens[hash_refresh_token("phone")].revoked_at is None
