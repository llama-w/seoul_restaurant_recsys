import argparse
from pathlib import Path

import psycopg

from seed_restaurants.db import connection_url
from seed_restaurants.loader import SchemaNotReadyError
from semas.load import MassDeactivationError, load
from semas.reader import ReadStats, read_csvs


def main() -> None:
    parser = argparse.ArgumentParser(
        description="소상공인 상가정보 CSV의 음식점을 place DB에 적재한다."
    )
    parser.add_argument(
        "--file",
        type=Path,
        action="append",
        required=True,
        help="여러 번 줄 수 있다. 준 파일 전체를 합친 것을 하나의 스냅샷으로 본다",
    )
    parser.add_argument(
        "--retire-synthetic",
        action="store_true",
        help="합성(synthetic) 음식점을 비활성화한다",
    )
    parser.add_argument(
        "--allow-mass-deactivate",
        action="store_true",
        help="적재 전 활성 수의 20%%를 넘는 폐업 처리를 허용한다",
    )
    args = parser.parse_args()

    stats = ReadStats()
    try:
        with psycopg.connect(connection_url()) as conn:
            report = load(
                conn,
                read_csvs(args.file, stats),
                retire_synthetic=args.retire_synthetic,
                allow_mass_deactivate=args.allow_mass_deactivate,
            )
    except (SchemaNotReadyError, MassDeactivationError) as e:
        raise SystemExit(str(e)) from e
    print(
        f"읽음 {stats.read}, 음식 {stats.food}, 적재 {report.loaded}, "
        f"좌표 오류로 건너뜀 {stats.skipped_coord}, 제외 업종 {stats.excluded}, "
        f"미매핑(ETC) 경고 {stats.unmapped}, "
        f"폐업 처리 {report.deactivated}, 합성 비활성화 {report.retired_synthetic}"
    )


if __name__ == "__main__":
    main()
