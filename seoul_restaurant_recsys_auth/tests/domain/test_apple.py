from datetime import UTC, datetime, timedelta

import pytest

from app.domain.apple import APPLE_ISSUER, AppleClaims, check_claims, nonce_hash
from app.domain.errors import InvalidAppleTokenError

NOW = datetime(2026, 12, 27, 12, 0, tzinfo=UTC)


def claims(**overrides) -> dict:
    values = {
        "iss": APPLE_ISSUER,
        "aud": "com.llamaw.tastile",
        "sub": "sub-1",
        "exp": int((NOW + timedelta(minutes=5)).timestamp()),
        "nonce": nonce_hash("raw"),
    }
    values.update(overrides)
    return values


def check(values: dict) -> AppleClaims:
    return check_claims(values, audience="com.llamaw.tastile", nonce="raw", now=NOW)


def test_nonce_hash_is_lowercase_hex_sha256():
    assert nonce_hash("abc") == (
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    )


def test_check_claims_returns_sub():
    assert check(claims()) == AppleClaims(sub="sub-1")


@pytest.mark.parametrize(
    "overrides",
    [
        {"iss": "https://evil.test"},
        {"aud": "com.other.app"},
        {"exp": int(NOW.timestamp())},
        {"exp": None},
        {"exp": "9999999999"},
        {"nonce": nonce_hash("other")},
        {"nonce": "raw"},
        {"nonce": None},
        {"sub": ""},
        {"sub": None},
    ],
    ids=[
        "iss",
        "aud",
        "expired",
        "no-exp",
        "text-exp",
        "nonce",
        "unhashed-nonce",
        "no-nonce",
        "empty-sub",
        "no-sub",
    ],
)
def test_check_claims_rejects_wrong_claim(overrides):
    with pytest.raises(InvalidAppleTokenError):
        check(claims(**overrides))
