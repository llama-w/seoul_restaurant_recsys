"""시연용 샘플 콘텐츠 CLI.

적재: uv run python -m sample_content --seed 42 --report sample_content/REPORT.md
정리: uv run python -m sample_content --purge
"""

import argparse
import os
import subprocess
import sys
from datetime import datetime
from pathlib import Path

from sample_content import loader, report
from sample_content.generator import KST, generate

DEFAULT_USERS = 1000
DEFAULT_LISTS = 2000
DEFAULT_SEED = 42
_LOAD_FLAGS = ("users", "lists", "seed", "report")


def _positive_int(text: str) -> int:
    value = int(text)
    if value < 1:
        raise argparse.ArgumentTypeError("1 이상이어야 합니다.")
    return value


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="sample_content")
    parser.add_argument("--users", type=_positive_int)
    parser.add_argument("--lists", type=_positive_int)
    parser.add_argument("--seed", type=int)
    parser.add_argument("--report", type=Path)
    parser.add_argument("--purge", action="store_true")
    ns = parser.parse_args(argv)
    if ns.purge and any(getattr(ns, f) is not None for f in _LOAD_FLAGS):
        parser.error("--purge 는 적재 인자와 함께 쓸 수 없습니다.")
    ns.users = ns.users or DEFAULT_USERS
    ns.lists = ns.lists or DEFAULT_LISTS
    ns.seed = DEFAULT_SEED if ns.seed is None else ns.seed
    return ns


def _commit() -> str:
    """SAMPLE_CONTENT_COMMIT 가 있으면 그 값 (서버에서 코드 묶음을 복사해 돌릴 때)."""
    if os.environ.get("SAMPLE_CONTENT_COMMIT"):
        return os.environ["SAMPLE_CONTENT_COMMIT"]
    try:
        out = subprocess.run(
            ["git", "rev-parse", "--short", "HEAD"],
            capture_output=True,
            text=True,
            check=True,
        )
        return out.stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return "unknown"


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    auth, place = loader.connect()
    try:
        if args.purge:
            result = loader.purge(auth, place)
            if result is None:
                print("정리할 샘플 데이터 없음")
            else:
                print(
                    f"지움: 사용자 {result.users}, 리스트 {result.lists}, 담은 가게 {result.items}, 좋아요 {result.likes}"
                )
            return 0
        places = loader.fetch_places(place)
        try:
            data = generate(
                places, args.users, args.lists, args.seed, loader.taken_nicknames(auth)
            )
        except ValueError as e:
            print(f"오류: {e}", file=sys.stderr)
            return 1
        counts = loader.load(auth, place, data)
        print(
            f"넣음: 사용자 {counts.users}, 리스트 {counts.lists}, 담은 가게 {counts.items}, 좋아요 {counts.likes}"
        )
        if data.skipped_districts:
            print(f"건너뛴 동네 (음식점 5곳 미만): {', '.join(data.skipped_districts)}")
        if args.report:
            meta = report.Meta(
                args.seed,
                args.users,
                args.lists,
                _commit(),
                datetime.now(KST).strftime("%Y-%m-%d %H:%M KST"),
                skipped=data.skipped_districts,
            )
            args.report.write_text(
                report.render(report.collect(auth, place), meta), encoding="utf-8"
            )
            print(f"리포트: {args.report}")
        return 0
    finally:
        auth.close()
        place.close()


if __name__ == "__main__":
    sys.exit(main())
