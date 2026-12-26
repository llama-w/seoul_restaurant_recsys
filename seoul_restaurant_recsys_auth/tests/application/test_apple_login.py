from datetime import timedelta

import pytest

from app.application.errors import AppleUnavailableError
from app.application.service.apple_login import AppleLoginService
from app.domain.apple import APPLE_ISSUER, APPLE_PROVIDER, nonce_hash
from app.domain.errors import InvalidAppleTokenError
from app.domain.token import hash_refresh_token
from tests.application.fakes import (
    NOW,
    FakeAppleClient,
    FakeClock,
    FakeRefreshTokenRepository,
    FakeTokenIssuer,
    FakeUserIdentityRepository,
)

BUNDLE_ID = "com.llamaw.tastile"


def claims(**overrides) -> dict:
    values = {
        "iss": APPLE_ISSUER,
        "aud": BUNDLE_ID,
        "sub": "sub-1",
        "exp": int(NOW.timestamp()) + 600,
        "nonce": nonce_hash("raw"),
    }
    values.update(overrides)
    return values


class World:
    def __init__(self, apple: FakeAppleClient | None = None):
        self.apple = apple or FakeAppleClient(claims())
        self.identities = FakeUserIdentityRepository()
        self.tokens = FakeRefreshTokenRepository()
        self.login = AppleLoginService(
            self.apple,
            self.identities,
            self.tokens,
            FakeTokenIssuer(),
            FakeClock(),
            timedelta(days=14),
            BUNDLE_ID,
        )


async def test_first_sub_creates_user_and_identity():
    world = World()

    pair = await world.login.execute("token", "raw")

    user_id = world.identities.identities[(APPLE_PROVIDER, "sub-1")]
    assert pair.access_token == f"access-{user_id}"
    assert world.identities.nicknames[user_id]
    stored = world.tokens.tokens[hash_refresh_token(pair.refresh_token)]
    assert (stored.user_id, stored.expires_at) == (user_id, NOW + timedelta(days=14))


async def test_same_sub_returns_same_user():
    world = World()

    first = await world.login.execute("token", "raw")
    second = await world.login.execute("token", "raw")

    assert first.access_token == second.access_token
    assert len(world.identities.identities) == 1


@pytest.mark.parametrize(
    "apple",
    [
        FakeAppleClient(verify_error=InvalidAppleTokenError()),
        FakeAppleClient(claims(iss="https://evil.test")),
        FakeAppleClient(claims(aud="com.other.app")),
        FakeAppleClient(claims(exp=int(NOW.timestamp()) - 1)),
        FakeAppleClient(claims(nonce=nonce_hash("other"))),
    ],
    ids=["signature", "iss", "aud", "expired", "nonce"],
)
async def test_bad_token_creates_no_user(apple):
    world = World(apple)

    with pytest.raises(InvalidAppleTokenError):
        await world.login.execute("token", "raw")
    assert world.identities.identities == {}
    assert world.tokens.tokens == {}


async def test_not_configured_raises_unavailable():
    world = World()
    world.apple.configured = False

    with pytest.raises(AppleUnavailableError):
        await world.login.execute("token", "raw")
    assert world.apple.calls == []
