from datetime import UTC, datetime, timedelta

import pytest

from app.domain.oauth import (
    LOGIN_CODE_TTL,
    STATE_TTL,
    OAuthAttempt,
    app_redirect_url,
    callback_error_code,
    challenge_of,
    hash_secret,
    is_valid_challenge,
    new_opaque_token,
    parse_member_id,
    verifier_matches,
)

NOW = datetime(2026, 12, 11, 12, 0, tzinfo=UTC)
# CHALLENGE 는 openssl 로 따로 계산한 값:
# printf %s "$VERIFIER" | openssl dgst -sha256 -binary | openssl base64 -A | tr '+/' '-_' | tr -d '='
VERIFIER = "tastile-test-verifier-0123456789abcdefghijklmnop"
CHALLENGE = "kmPBDSf5l1yOz_gaRq8V_4MVWg2lAkuLw6JFrjkZtEk"


def attempt(**overrides) -> OAuthAttempt:
    values = {
        "state_hash": "s" * 64,
        "challenge": CHALLENGE,
        "login_code_hash": None,
        "user_id": None,
        "expires_at": NOW + STATE_TTL,
    }
    values.update(overrides)
    return OAuthAttempt(**values)


def test_challenge_is_base64url_sha256_of_verifier_without_padding():
    assert challenge_of(VERIFIER) == CHALLENGE


@pytest.mark.parametrize(
    "challenge, valid",
    [
        (CHALLENGE, True),
        (CHALLENGE[:-1], False),  # 42자
        (CHALLENGE + "A", False),  # 44자
        (CHALLENGE[:-1] + "=", False),  # 패딩·다른 문자
        (CHALLENGE[:-1] + "+", False),
        ("", False),
    ],
)
def test_only_43_char_base64url_challenge_is_valid(challenge, valid):
    assert is_valid_challenge(challenge) is valid


def test_verifier_matches_only_its_own_challenge():
    assert verifier_matches(VERIFIER, CHALLENGE)
    assert not verifier_matches(VERIFIER + "x", CHALLENGE)
    assert not verifier_matches("", CHALLENGE)


def test_state_is_usable_before_expiry_and_before_login_code_is_issued():
    assert attempt().state_usable(NOW)
    assert not attempt().state_usable(NOW + STATE_TTL)  # 만료
    assert not attempt(login_code_hash="c" * 64, user_id=1).state_usable(NOW)  # 재사용


def test_login_code_is_usable_only_until_expiry_with_a_user():
    issued = attempt(
        login_code_hash="c" * 64, user_id=1, expires_at=NOW + LOGIN_CODE_TTL
    )

    assert issued.login_code_usable(NOW + LOGIN_CODE_TTL - timedelta(seconds=1))
    assert not issued.login_code_usable(NOW + LOGIN_CODE_TTL)
    assert not attempt().login_code_usable(NOW)  # 아직 발급 전


def test_ttls_follow_spec():
    assert STATE_TTL == timedelta(minutes=10)
    assert LOGIN_CODE_TTL == timedelta(seconds=60)


def test_hash_secret_is_sha256_hex_and_not_the_raw_value():
    hashed = hash_secret("raw")

    assert len(hashed) == 64 and hashed != "raw"
    assert hashed == hash_secret("raw")


def test_new_opaque_tokens_are_long_and_unique():
    tokens = {new_opaque_token() for _ in range(100)}

    assert len(tokens) == 100
    assert all(len(token) >= 43 for token in tokens)


@pytest.mark.parametrize(
    "body, expected",
    [
        ({"id": 123456789}, 123456789),
        ({"id": 1, "kakao_account": {"email": "x@y.z"}, "properties": {}}, 1),
        ({"id": "123"}, None),  # 문자열
        ({"id": True}, None),  # bool 은 int 의 하위형
        ({"id": 0}, None),
        ({"id": -5}, None),
        ({}, None),
        ([], None),
        (None, None),
    ],
)
def test_parse_member_id_accepts_only_positive_integer_id(body, expected):
    assert parse_member_id(body) == expected


def test_app_redirect_url_carries_login_code_or_error():
    assert app_redirect_url(code="a b") == "tastile://auth/kakao?code=a+b"
    assert app_redirect_url(error="AUTH_KAKAO_CANCELLED") == (
        "tastile://auth/kakao?error=AUTH_KAKAO_CANCELLED"
    )
    assert app_redirect_url() == "tastile://auth/kakao?error=AUTH_KAKAO_FAILED"


@pytest.mark.parametrize(
    "kakao_error, expected",
    [
        ("access_denied", "AUTH_KAKAO_CANCELLED"),
        ("consent_required", "AUTH_KAKAO_FAILED"),
        ("server_error", "AUTH_KAKAO_FAILED"),
    ],
)
def test_only_access_denied_is_cancel(kakao_error, expected):
    assert callback_error_code(kakao_error) == expected
