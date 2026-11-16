import psycopg
import pytest
from redis.exceptions import ConnectionError as RedisConnectionError
from redis.exceptions import TimeoutError as RedisTimeoutError

from app.adapter.inbound.messaging.wiring import is_transient, worker_settings
from app.application.port_out.vector_reader import VectorStoreUnavailableError


@pytest.mark.parametrize(
    "error",
    [
        psycopg.OperationalError("connection refused"),
        VectorStoreUnavailableError("down"),
        RedisConnectionError("down"),
        RedisTimeoutError("slow"),
    ],
)
def test_infrastructure_errors_are_transient(error):
    assert is_transient(error)


@pytest.mark.parametrize(
    "error", [ValueError("bug"), KeyError("x"), psycopg.errors.UndefinedTable("t")]
)
def test_other_errors_are_not_transient(error):
    assert not is_transient(error)


def test_worker_settings_defaults_and_env():
    assert worker_settings({}).bootstrap == "localhost:9094"
    s = worker_settings(
        {
            "RC_KAFKA_BOOTSTRAP": "kafka:9092",
            "RC_DB_URL": "postgresql://u:p@postgres:5432/rc",
            "REDIS_URL": "redis://redis:6379/0",
        }
    )
    assert (s.bootstrap, s.db_url, s.redis_url) == (
        "kafka:9092",
        "postgresql://u:p@postgres:5432/rc",
        "redis://redis:6379/0",
    )
    assert s.group_id == "recommend-worker"
    assert s.topic == "place.review-created"
