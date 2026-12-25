import argparse
from pathlib import Path

import psycopg

from menus.load import MenuShrinkError, load
from menus.reader import read_restaurants
from seed_restaurants.db import connection_url
from seed_restaurants.loader import SchemaNotReadyError


def main() -> None:
    parser = argparse.ArgumentParser(
        description="서울관광재단 메뉴 CSV를 place DB의 가게에 붙인다. 상가정보(semas)를 먼저 적재한다."
    )
    parser.add_argument("--korean", type=Path, required=True, help="한국어 메뉴 CSV")
    parser.add_argument(
        "--english", type=Path, required=True, help="영어 메뉴 CSV (구 이름)"
    )
    parser.add_argument(
        "--allow-shrink",
        action="store_true",
        help="메뉴가 붙은 가게가 이전의 80%% 미만으로 줄어도 적재한다",
    )
    args = parser.parse_args()

    restaurants = read_restaurants(args.korean, args.english)
    try:
        with psycopg.connect(connection_url()) as conn:
            report = load(conn, restaurants, allow_shrink=args.allow_shrink)
    except (SchemaNotReadyError, MenuShrinkError) as e:
        raise SystemExit(str(e)) from e
    print(
        f"읽은 식당 {report.read}, 붙은 가게 {report.matched}, 애매함 {report.ambiguous}, "
        f"못 찾음 {report.not_found}, 뺀 메뉴 {report.dropped}, 저장한 메뉴 {report.stored}"
    )


if __name__ == "__main__":
    main()
