import argparse
import os

import psycopg

from seed_restaurants.generator import generate_restaurants
from seed_restaurants.loader import SchemaNotReadyError, upsert_restaurants


def connection_url() -> str:
    """PLACE_DB_URL(JDBC 형식도 허용) 또는 POSTGRES_* 환경변수에서 접속 URL을 만든다."""
    url = os.environ.get("PLACE_DB_URL")
    if url:
        return url.removeprefix("jdbc:").split("?")[0]
    user = os.environ.get("POSTGRES_USER", "postgres")
    password = os.environ.get("POSTGRES_PASSWORD", "postgres")
    return f"postgresql://{user}:{password}@localhost:5432/place"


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
