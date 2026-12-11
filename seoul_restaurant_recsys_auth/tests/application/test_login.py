from datetime import timedelta

import pytest

from app.application.errors import InvalidCredentialsError
from app.application.service.login import LoginService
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


@pytest.fixture
def users():
    return FakeUserRepository()


@pytest.fixture
def tokens():
    return FakeRefreshTokenRepository()


@pytest.fixture
def hasher():
    return FakeHasher()


@pytest.fixture
async def login(users, tokens, hasher):
    await SignupService(users, hasher).execute("user@example.com", "password123")
    return LoginService(
        users, tokens, hasher, FakeTokenIssuer(), FakeClock(), timedelta(days=14)
    )


async def test_login_issues_token_pair(login):
    pair = await login.execute("User@Example.com", "password123")

    assert pair.access_token == "access-1"
    assert pair.refresh_token == "refresh-1"
    assert pair.expires_in == 900


async def test_refresh_token_is_stored_hashed_with_14_day_expiry(login, tokens):
    pair = await login.execute("user@example.com", "password123")

    stored = tokens.tokens[hash_refresh_token(pair.refresh_token)]
    assert pair.refresh_token not in tokens.tokens
    assert stored.user_id == 1
    assert stored.expires_at == NOW + timedelta(days=14)
    assert stored.revoked_at is None


async def test_wrong_password_is_rejected(login):
    with pytest.raises(InvalidCredentialsError):
        await login.execute("user@example.com", "wrong-password")


async def test_unknown_email_is_rejected_after_dummy_verification(login, hasher):
    with pytest.raises(InvalidCredentialsError):
        await login.execute("nobody@example.com", "password123")

    assert hasher.dummy_calls == 1


async def test_synthetic_user_cannot_login(login, users, hasher):
    users.add_synthetic("synthetic@example.com")

    with pytest.raises(InvalidCredentialsError):
        await login.execute("synthetic@example.com", "password123")

    assert hasher.dummy_calls == 1


async def test_malformed_email_is_treated_as_invalid_credentials(login):
    with pytest.raises(InvalidCredentialsError):
        await login.execute("not-an-email", "password123")


async def test_login_deletes_only_this_users_expired_tokens(login, tokens):
    await tokens.add(1, "expired-mine", NOW - timedelta(seconds=1))
    await tokens.add(1, "live-mine", NOW + timedelta(seconds=1))
    await tokens.add(2, "expired-other", NOW - timedelta(days=1))

    pair = await login.execute("user@example.com", "password123")

    assert set(tokens.tokens) == {
        "live-mine",
        "expired-other",
        hash_refresh_token(pair.refresh_token),
    }
