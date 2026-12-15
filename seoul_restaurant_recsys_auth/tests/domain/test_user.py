import pytest

from app.domain.errors import InvalidEmailError, InvalidPasswordError
from app.domain.token import hash_refresh_token
from app.domain.user import is_test_email, normalize_email, validate_password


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


@pytest.mark.parametrize(
    ("email", "expected"),
    [
        ("user@example.com", True),
        ("qa@test.local", True),
        ("demo@tastile.local", True),
        ("me@gmail.com", False),
        ("me@sub.example.com", False),
        ("me@example.com.kr", False),
        (None, False),
    ],
)
def test_is_test_email_matches_test_domains_exactly(email, expected):
    assert is_test_email(email) is expected
