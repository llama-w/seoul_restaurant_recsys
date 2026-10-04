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
