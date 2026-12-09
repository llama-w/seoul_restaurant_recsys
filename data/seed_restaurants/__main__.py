import argparse

import psycopg

from seed_restaurants.db import connection_url
from seed_restaurants.generator import generate_restaurants
from seed_restaurants.loader import SchemaNotReadyError, upsert_restaurants


def main() -> None:
    parser = argparse.ArgumentParser(description="합성 음식점을 place DB에 적재한다.")
    parser.add_argument("--count", type=int, default=50000)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    restaurants = generate_restaurants(args.count, args.seed)
    try:
        with psycopg.connect(connection_url()) as conn:
            loaded = upsert_restaurants(conn, restaurants)
    except SchemaNotReadyError as e:
        raise SystemExit(str(e)) from e
    print(f"{loaded}건 적재 (seed={args.seed})")


if __name__ == "__main__":
    main()
