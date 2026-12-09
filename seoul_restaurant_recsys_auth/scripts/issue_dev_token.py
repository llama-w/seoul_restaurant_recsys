"""개발용 액세스 토큰을 발급한다 (gateway 확인용, 서비스 코드에 포함되지 않음).

uv run python -m scripts.issue_dev_token --sub 1000000 [--expired] [--wrong-key]
"""

import argparse
import re
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

from app.adapter.outbound.security.jwt_issuer import JwtTokenIssuer
from app.core.config import Settings

_POSITIVE_INT = re.compile(r"[1-9][0-9]*")
_BIGINT_MAX = 9223372036854775807


class _FixedClock:
    def __init__(self, now: datetime):
        self._now = now

    def now(self) -> datetime:
        return self._now


def _user_id(value: str) -> int:
    if not _POSITIVE_INT.fullmatch(value) or int(value) > _BIGINT_MAX:
        raise argparse.ArgumentTypeError(f"양의 정수가 아니다: {value!r}")
    return int(value)


def _parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="개발용 액세스 토큰 발급")
    parser.add_argument("--sub", type=_user_id, required=True, help="유저 id")
    parser.add_argument("--expired", action="store_true", help="exp를 과거로")
    parser.add_argument(
        "--wrong-key", action="store_true", help="즉석에서 만든 다른 RSA 키로 서명"
    )
    return parser.parse_args(argv)


def _random_private_key() -> str:
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    return key.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    ).decode()


def main(argv: list[str] | None = None, keys_dir: Path = Path(".keys")) -> None:
    args = _parse_args(sys.argv[1:] if argv is None else argv)
    settings = Settings()

    if args.wrong_key:
        private_key = _random_private_key()
    else:
        private_path = keys_dir / "private.pem"
        if not private_path.is_file():
            print(
                f"{private_path} 없음: 먼저 "
                "`uv run python -m scripts.generate_dev_keys`를 실행한다",
                file=sys.stderr,
            )
            raise SystemExit(1)
        private_key = private_path.read_text()

    now = datetime.now(UTC)
    if args.expired:
        now -= timedelta(seconds=settings.access_token_ttl_seconds + 60)

    issuer = JwtTokenIssuer(
        private_key=private_key,
        issuer=settings.jwt_issuer,
        ttl_seconds=settings.access_token_ttl_seconds,
        clock=_FixedClock(now),
    )
    print(issuer.issue_access_token(args.sub).token)


if __name__ == "__main__":
    main()
