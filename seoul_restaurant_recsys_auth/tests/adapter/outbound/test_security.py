from datetime import UTC, datetime, timedelta

import jwt
import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

from app.adapter.outbound.security.argon2_hasher import Argon2PasswordHasher
from app.adapter.outbound.security.jwt_issuer import JwtTokenIssuer
from tests.application.fakes import FakeClock


def pem_pair() -> tuple[str, str]:
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    private = key.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    ).decode()
    public = (
        key.public_key()
        .public_bytes(
            serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo
        )
        .decode()
    )
    return private, public


async def test_hasher_hashes_with_argon2_and_verifies():
    hasher = Argon2PasswordHasher()

    password_hash = await hasher.hash("password123")

    assert password_hash.startswith("$argon2")
    assert "password123" not in password_hash
    assert await hasher.verify(password_hash, "password123") is True
    assert await hasher.verify(password_hash, "wrong-password") is False


async def test_hasher_verify_returns_false_for_malformed_hash():
    assert await Argon2PasswordHasher().verify("not-a-hash", "password123") is False


async def test_hasher_dummy_verify_completes_without_error():
    await Argon2PasswordHasher().dummy_verify("password123")


def test_access_token_is_rs256_with_expected_claims():
    private, public = pem_pair()
    clock = FakeClock(datetime(2026, 1, 1, 12, 0, tzinfo=UTC))
    issuer = JwtTokenIssuer(private, "tastile-auth", 900, clock)

    access = issuer.issue_access_token(42)

    claims = jwt.decode(
        access.token,
        public,
        algorithms=["RS256"],
        issuer="tastile-auth",
        options={"verify_exp": False},
    )
    assert jwt.get_unverified_header(access.token)["alg"] == "RS256"
    assert claims["sub"] == "42"
    assert claims["exp"] - claims["iat"] == 900
    assert claims["iat"] == int(clock.now().timestamp())
    assert access.expires_in == 900
    assert timedelta(seconds=claims["exp"] - claims["iat"]) == timedelta(minutes=15)


def test_access_token_does_not_verify_with_another_key():
    private, _ = pem_pair()
    _, other_public = pem_pair()
    token = (
        JwtTokenIssuer(private, "tastile-auth", 900, FakeClock())
        .issue_access_token(1)
        .token
    )

    with pytest.raises(jwt.InvalidSignatureError):
        jwt.decode(
            token, other_public, algorithms=["RS256"], options={"verify_exp": False}
        )


def test_refresh_tokens_are_long_unique_and_url_safe():
    private, _ = pem_pair()
    issuer = JwtTokenIssuer(private, "tastile-auth", 900, FakeClock())

    tokens = {issuer.generate_refresh_token() for _ in range(50)}

    assert len(tokens) == 50
    assert all(
        len(t) >= 43 and all(c.isalnum() or c in "-_" for c in t) for t in tokens
    )
