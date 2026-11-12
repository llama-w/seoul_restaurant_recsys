from pathlib import Path

import psycopg
import pytest
import redis
from testcontainers.community.postgres import PostgresContainer
from testcontainers.community.redis import RedisContainer

SIM_SCHEMA = Path(__file__).resolve().parents[3] / "data" / "sim_users" / "schema.sql"
RC_SQL = (
    Path(__file__).resolve().parents[2]
    / "migrations"
    / "sql"
    / "0001_create_rc_tables.sql"
)


@pytest.fixture(scope="session")
def pg_url():
    with PostgresContainer("postgres:16-alpine", driver=None) as pg:
        yield pg.get_connection_url()


@pytest.fixture
def clean_pg(pg_url):
    """매 테스트마다 빈 DB 상태 (public 스키마 재생성)."""
    with psycopg.connect(pg_url, autocommit=True) as conn:
        conn.execute("DROP SCHEMA IF EXISTS sim CASCADE")
        conn.execute("DROP SCHEMA public CASCADE")
        conn.execute("CREATE SCHEMA public")
    return pg_url


@pytest.fixture
def rc_tables(clean_pg):
    """Alembic 0001 이 만드는 rc 테이블 (같은 SQL 파일을 읽는다)."""
    with psycopg.connect(clean_pg, autocommit=True) as conn:
        conn.execute(RC_SQL.read_text())
    return clean_pg


@pytest.fixture
def interaction_table(rc_tables):
    """rc 테이블 + data/sim_users/schema.sql(sim.*)을 적용한다 (data 패키지는 import 하지 않음)."""
    with psycopg.connect(rc_tables, autocommit=True) as conn:
        conn.execute(SIM_SCHEMA.read_text())
    return rc_tables


@pytest.fixture(scope="session")
def redis_container():
    with RedisContainer("redis:7-alpine") as r:
        yield r


@pytest.fixture
def raw_redis(redis_container):
    client = redis.Redis(
        host=redis_container.get_container_host_ip(),
        port=int(redis_container.get_exposed_port(6379)),
        decode_responses=False,
    )
    client.flushall()
    yield client
    client.close()
