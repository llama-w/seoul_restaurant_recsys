import pytest

from app.domain.errors import InvalidEmailError, InvalidPasswordError
from app.domain.token import hash_refresh_token
from app.domain.user import normalize_email, validate_password


def test_normalize_email_strips_and_lowercases():
    assert normalize_email("  User@Example.COM ") == "user@example.com"


@pytest.mark.parametrize(
    "raw",
    [
        "",
        "abc",
        "a@b",
        "a b@c.com",
        "@x.com",
        "a@.com",
        "a@@b.com",
        "a" * 320 + "@x.com",
    ],
)
def test_normalize_email_rejects_invalid_values(raw):
    with pytest.raises(InvalidEmailError):
        normalize_email(raw)


@pytest.mark.parametrize("length", [8, 9, 128])
def test_validate_password_accepts_length_8_to_128(length):
    validate_password("p" * length)


@pytest.mark.parametrize("length", [0, 1, 7, 129])
def test_validate_password_rejects_other_lengths(length):
    with pytest.raises(InvalidPasswordError):
        validate_password("p" * length)


def test_refresh_token_hash_is_deterministic_sha256_hex():
    first = hash_refresh_token("token")

    assert first == hash_refresh_token("token")
    assert first != hash_refresh_token("other")
    assert len(first) == 64
    assert first != "token"
