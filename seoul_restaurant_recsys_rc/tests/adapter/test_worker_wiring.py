import tomllib
from pathlib import Path

import psycopg
import pytest
from redis.exceptions import ConnectionError as RedisConnectionError
from redis.exceptions import TimeoutError as RedisTimeoutError

from app.adapter.inbound.messaging.wiring import (
    is_transient,
    worker_settings,
)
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
    defaults = worker_settings({})
    assert defaults.stream == "place.visit-rating-changed"
    assert defaults.group == "recommend-worker"
    assert defaults.consumer == "worker-1"
    assert defaults.claim_min_idle_ms == 60_000
    s = worker_settings(
        {
            "RC_WORKER_CONSUMER": "worker-2",
            "RC_DB_URL": "postgresql://u:p@postgres:5432/rc",
            "REDIS_URL": "redis://redis:6379/0",
        }
    )
    assert (s.consumer, s.db_url, s.redis_url) == (
        "worker-2",
        "postgresql://u:p@postgres:5432/rc",
        "redis://redis:6379/0",
    )


def test_worker_has_no_kafka_client():
    root = Path(__file__).resolve().parents[2]
    pyproject = tomllib.loads((root / "pyproject.toml").read_text())
    assert not any(
        d.startswith("aiokafka") for d in pyproject["project"]["dependencies"]
    )
    for py in (root / "app").rglob("*.py"):
        assert "aiokafka" not in py.read_text(), py
