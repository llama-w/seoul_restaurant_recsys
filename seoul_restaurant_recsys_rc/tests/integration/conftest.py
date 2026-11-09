from pathlib import Path

import psycopg
import pytest
import redis
from testcontainers.community.postgres import PostgresContainer
from testcontainers.community.redis import RedisContainer

SIM_SCHEMA = Path(__file__).resolve().parents[3] / "data" / "sim_users" / "schema.sql"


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
def interaction_table(clean_pg):
    """data/sim_users/schema.sql 을 읽어 그대로 적용한다 (data 패키지는 import 하지 않음)."""
    with psycopg.connect(clean_pg, autocommit=True) as conn:
        conn.execute(SIM_SCHEMA.read_text())
    return clean_pg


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
