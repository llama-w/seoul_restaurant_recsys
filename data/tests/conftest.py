import time
from pathlib import Path

import psycopg
import pytest
from testcontainers.community.postgres import PostgresContainer

MIGRATION_DIR = (
    Path(__file__).resolve().parents[2]
    / "seoul_restaurant_recsys_place/src/main/resources/db/migration"
)


def _version(path: Path) -> int:
    return int(path.name.split("__")[0].removeprefix("V"))


def migrations() -> list[Path]:
    """place의 Flyway 마이그레이션을 버전 순서대로 반환한다."""
    return sorted(MIGRATION_DIR.glob("V*__*.sql"), key=_version)


@pytest.fixture(scope="session")
def postgis_url():
    """place의 Flyway 마이그레이션을 모두 적용한 PostGIS 컨테이너 (스키마 단일 출처는 place)."""
    with PostgresContainer("postgis/postgis:17-3.5", driver=None) as container:
        url = container.get_connection_url()
        # postgis 이미지는 초기화 중 한 번 재시작하므로 연결이 될 때까지 재시도한다
        for _ in range(30):
            try:
                with psycopg.connect(url) as conn:
                    for migration in migrations():
                        conn.execute(migration.read_text())
                break
            except psycopg.OperationalError:
                time.sleep(1)
        else:
            raise RuntimeError("PostGIS 컨테이너에 연결하지 못했습니다.")
        yield url


@pytest.fixture
def conn(postgis_url):
    with psycopg.connect(postgis_url, autocommit=True) as connection:
        connection.execute(
            "TRUNCATE restaurant_stat, restaurant RESTART IDENTITY CASCADE"
        )
        yield connection
