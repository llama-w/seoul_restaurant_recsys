from datetime import UTC, datetime

import jwt
import pytest

from scripts.generate_dev_keys import generate_keypair
from scripts.issue_dev_token import main


@pytest.fixture(autouse=True)
def _default_token_settings(monkeypatch):
    # 스크립트는 Settings()(env AUTH_*)를 읽는다. 셸 환경과 무관하게 스펙 기본값으로 고정
    monkeypatch.delenv("AUTH_JWT_ISSUER", raising=False)
    monkeypatch.delenv("AUTH_ACCESS_TOKEN_TTL_SECONDS", raising=False)


@pytest.fixture
def keys_dir(tmp_path):
    directory = tmp_path / ".keys"
    generate_keypair(directory)
    return directory


def _issue(capsys, keys_dir, *args: str) -> str:
    main([*args], keys_dir=keys_dir)
    out = capsys.readouterr().out
    lines = out.splitlines()
    assert len(lines) == 1
    return lines[0]


def test_issues_rs256_token_with_auth_claims(capsys, keys_dir):
    token = _issue(capsys, keys_dir, "--sub", "1000000")

    claims = jwt.decode(
        token,
        (keys_dir / "public.pem").read_text(),
        algorithms=["RS256"],
        issuer="tastile-auth",
    )
    assert claims["sub"] == "1000000"
    assert claims["iss"] == "tastile-auth"
    assert claims["exp"] - claims["iat"] == 900
    assert jwt.get_unverified_header(token)["alg"] == "RS256"


def test_expired_flag_issues_token_with_past_exp(capsys, keys_dir):
    token = _issue(capsys, keys_dir, "--sub", "1000000", "--expired")

    claims = jwt.decode(
        token,
        (keys_dir / "public.pem").read_text(),
        algorithms=["RS256"],
        options={"verify_exp": False},
    )
    assert claims["exp"] < datetime.now(UTC).timestamp()
    assert claims["exp"] - claims["iat"] == 900
    with pytest.raises(jwt.ExpiredSignatureError):
        jwt.decode(token, (keys_dir / "public.pem").read_text(), algorithms=["RS256"])


def test_wrong_key_flag_fails_signature_check_with_dev_public_key(capsys, keys_dir):
    token = _issue(capsys, keys_dir, "--sub", "1000000", "--wrong-key")

    with pytest.raises(jwt.InvalidSignatureError):
        jwt.decode(token, (keys_dir / "public.pem").read_text(), algorithms=["RS256"])
    claims = jwt.decode(token, options={"verify_signature": False})
    assert claims["sub"] == "1000000"
    assert claims["iss"] == "tastile-auth"


@pytest.mark.parametrize("sub", ["0", "abc", "-1", "+5", "1.0", " 5"])
def test_invalid_sub_exits_with_code_2(capsys, keys_dir, sub):
    with pytest.raises(SystemExit) as exc:
        main(["--sub", sub], keys_dir=keys_dir)

    assert exc.value.code == 2
    assert capsys.readouterr().out == ""


def test_missing_private_key_exits_with_guidance(capsys, tmp_path):
    with pytest.raises(SystemExit) as exc:
        main(["--sub", "1"], keys_dir=tmp_path / "missing")

    assert exc.value.code != 0
    assert "generate_dev_keys" in capsys.readouterr().err
