import logging

import pytest

from app.application.errors import (
    AppleReauthRequiredError,
    AppleUnavailableError,
    AuthRequiredError,
    InvalidAppleCodeError,
)
from app.application.service.delete_account import DeleteAccountService
from app.domain.apple import APPLE_PROVIDER
from app.domain.oauth import KAKAO_PROVIDER
from tests.application.fakes import (
    FakeAppleClient,
    FakeClock,
    FakeUserDeletionOutbox,
    FakeUserIdentityRepository,
    FakeUserRepository,
)

CODE = "apple-authorization-code-raw"


class World:
    def __init__(self, apple: FakeAppleClient | None = None):
        self.apple = apple or FakeAppleClient()
        self.users = FakeUserRepository()
        self.identities = FakeUserIdentityRepository()
        self.outbox = FakeUserDeletionOutbox()
        self.delete = DeleteAccountService(
            self.users, self.identities, self.apple, self.outbox, FakeClock()
        )

    def user(self, provider: str | None = APPLE_PROVIDER) -> int:
        user_id = self.users.add_synthetic("user@example.com").id
        if provider:
            self.identities.identities[(provider, "sub-1")] = user_id
        return user_id

    def deleted(self) -> bool:
        return not self.users.users and len(self.outbox.events) == 1

    def kept(self) -> bool:
        return len(self.users.users) == 1 and not self.outbox.events


@pytest.mark.parametrize("code", [None, ""])
async def test_apple_user_without_code_is_reauth_required(code):
    world = World()
    user_id = world.user()

    with pytest.raises(AppleReauthRequiredError):
        await world.delete.execute(user_id, None, code)
    assert world.kept()
    assert world.apple.calls == []


async def test_apple_user_with_code_exchanges_then_revokes_then_deletes():
    world = World()
    user_id = world.user()

    await world.delete.execute(user_id, "r-1", CODE)

    assert world.apple.calls == ["exchange", "revoke"]
    assert world.apple.revoked == [f"refresh-of-{CODE}"]
    assert world.deleted()


async def test_invalid_grant_keeps_user():
    world = World(FakeAppleClient(exchange_error=InvalidAppleCodeError()))
    user_id = world.user()

    with pytest.raises(InvalidAppleCodeError):
        await world.delete.execute(user_id, None, CODE)
    assert world.kept()
    assert world.apple.calls == ["exchange"]


@pytest.mark.parametrize(
    "failing, calls",
    [("exchange_error", ["exchange"]), ("revoke_error", ["exchange", "revoke"])],
)
async def test_apple_unavailable_still_deletes_and_warns(failing, calls, caplog):
    world = World(FakeAppleClient(**{failing: AppleUnavailableError("timeout")}))
    user_id = world.user()

    await world.delete.execute(user_id, None, CODE)

    assert world.deleted()
    assert world.apple.calls == calls
    assert skip_reasons(caplog) == ["unavailable"]
    assert CODE not in caplog.text


async def test_not_configured_skips_revoke_and_deletes(caplog):
    world = World()
    world.apple.configured = False
    user_id = world.user()

    await world.delete.execute(user_id, None, CODE)

    assert world.deleted()
    assert world.apple.calls == []
    assert skip_reasons(caplog) == ["not-configured"]


@pytest.mark.parametrize("provider", [None, KAKAO_PROVIDER])
@pytest.mark.parametrize("code", [None, CODE])
async def test_email_and_kakao_users_do_not_call_apple(provider, code):
    world = World()
    user_id = world.user(provider)

    await world.delete.execute(user_id, None, code)

    assert world.deleted()
    assert world.apple.calls == []


async def test_missing_user_is_auth_required():
    world = World()

    with pytest.raises(AuthRequiredError):
        await world.delete.execute(99, None, None)


def skip_reasons(caplog) -> list[str]:
    return [
        record.reason
        for record in caplog.records
        if record.levelno == logging.WARNING
        and record.getMessage() == "apple revoke skipped"
    ]
