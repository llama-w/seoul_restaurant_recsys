import os
import subprocess
import sys
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parents[2]

# 3일차에 schema.sql / data 의 schema.sql 이 만들던 DDL (이관 전 상태를 재현한다)
LEGACY_DDL = """
CREATE TABLE public.interaction (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id bigint NOT NULL,
    restaurant_id bigint NOT NULL,
    event_type varchar(20) NOT NULL,
    rating smallint,
    occurred_at timestamptz NOT NULL
);
CREATE INDEX idx_interaction_user_occurred ON public.interaction (user_id, occurred_at);
CREATE INDEX idx_interaction_occurred ON public.interaction (occurred_at);
CREATE TABLE model_run (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    trained_at timestamptz NOT NULL,
    params jsonb NOT NULL,
    metrics jsonb
);
"""


def alembic(url: str, *args: str) -> subprocess.CompletedProcess:
    """`alembic` 실행 파일을 프로젝트 루트에서 RC_DB_URL(JDBC 형식)로 실행한다."""
    env = {**os.environ, "RC_DB_URL": "jdbc:" + url + "?ssl=false", "PYTHONPATH": ""}
    return subprocess.run(
        [Path(sys.executable).parent / "alembic", *args],
        cwd=ROOT,
        env=env,
        capture_output=True,
        text=True,
        timeout=120,
        check=False,
    )


def test_upgrade_head_twice_creates_tables_and_indexes(clean_pg):
    first = alembic(clean_pg, "upgrade", "head")
    assert first.returncode == 0, first.stderr
    second = alembic(clean_pg, "upgrade", "head")
    assert second.returncode == 0, second.stderr
    with psycopg.connect(clean_pg) as conn:
        tables = {
            r[0]
            for r in conn.execute(
                "SELECT tablename FROM pg_tables WHERE schemaname = 'public'"
            )
        }
        indexes = {
            r[0]
            for r in conn.execute(
                "SELECT indexname FROM pg_indexes WHERE tablename = 'interaction'"
            )
        }
    assert {"interaction", "model_run", "alembic_version"} <= tables
    assert {"idx_interaction_user_occurred", "idx_interaction_occurred"} <= indexes


def test_upgrade_on_existing_schema_sql_database_keeps_rows(clean_pg):
    with psycopg.connect(clean_pg, autocommit=True) as conn:
        conn.execute(LEGACY_DDL)
        conn.execute(
            "INSERT INTO interaction (user_id, restaurant_id, event_type, rating, occurred_at) "
            "VALUES (1, 2, 'CLICK', NULL, now())"
        )
        conn.execute(
            "INSERT INTO model_run (trained_at, params) VALUES (now(), '{}'::jsonb)"
        )
    result = alembic(clean_pg, "upgrade", "head")
    assert result.returncode == 0, result.stderr
    with psycopg.connect(clean_pg) as conn:
        assert conn.execute("SELECT count(*) FROM interaction").fetchone()[0] == 1
        assert conn.execute("SELECT count(*) FROM model_run").fetchone()[0] == 1


def test_downgrade_is_not_supported(clean_pg):
    assert alembic(clean_pg, "upgrade", "head").returncode == 0
    result = alembic(clean_pg, "downgrade", "base")
    assert result.returncode != 0
    assert "NotImplementedError" in result.stderr
