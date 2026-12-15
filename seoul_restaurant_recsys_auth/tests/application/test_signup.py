import pytest

from app.application.errors import EmailTakenError
from app.application.service.signup import SignupService
from app.domain.errors import InvalidEmailError, InvalidPasswordError
from tests.application.fakes import FakeHasher, FakeUserRepository


@pytest.fixture
def users():
    return FakeUserRepository()


@pytest.fixture
def hasher():
    return FakeHasher()


@pytest.fixture
def service(users, hasher):
    return SignupService(users, hasher)


async def test_signup_stores_normalized_email_and_hash_not_password(service, users):
    result = await service.execute("User@Example.com", "password123")

    assert (result.id, result.email) == (1, "user@example.com")
    stored = users.users["user@example.com"]
    assert stored.password_hash == "hashed:password123"
    assert stored.password_hash != "password123"


async def test_duplicate_email_is_rejected_ignoring_case(service):
    await service.execute("user@example.com", "password123")

    with pytest.raises(EmailTakenError):
        await service.execute("USER@example.com", "password123")


async def test_invalid_input_is_rejected_before_hashing(service, hasher):
    with pytest.raises(InvalidEmailError):
        await service.execute("not-an-email", "password123")
    with pytest.raises(InvalidPasswordError):
        await service.execute("user@example.com", "short")

    assert hasher.hash_calls == 0


async def test_test_domain_signup_is_marked_as_test_and_others_are_not(service, users):
    await service.execute("qa@example.com", "password123")
    await service.execute("me@gmail.com", "password123")

    assert users.users["qa@example.com"].is_test is True
    assert users.users["me@gmail.com"].is_test is False
