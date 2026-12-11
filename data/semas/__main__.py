import argparse
from pathlib import Path

import psycopg

from seed_restaurants.db import connection_url
from seed_restaurants.loader import SchemaNotReadyError
from semas.load import load
from semas.reader import ReadStats, read_csv


def main() -> None:
    parser = argparse.ArgumentParser(
        description="소상공인 상가정보 CSV의 음식점을 place DB에 적재한다."
    )
    parser.add_argument("--file", type=Path, required=True)
    parser.add_argument(
        "--retire-synthetic",
        action="store_true",
        help="합성(synthetic) 음식점을 비활성화한다",
    )
    args = parser.parse_args()

    stats = ReadStats()
    try:
        with psycopg.connect(connection_url()) as conn:
            report = load(
                conn, read_csv(args.file, stats), retire_synthetic=args.retire_synthetic
            )
    except SchemaNotReadyError as e:
        raise SystemExit(str(e)) from e
    print(
        f"읽음 {stats.read}, 음식 {stats.food}, 적재 {report.loaded}, "
        f"좌표 오류로 건너뜀 {stats.skipped_coord}, 제외 업종 {stats.excluded}, "
        f"미매핑(ETC) 경고 {stats.unmapped}, "
        f"폐업 처리 {report.deactivated}, 합성 비활성화 {report.retired_synthetic}"
    )


if __name__ == "__main__":
    main()
