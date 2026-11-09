from datetime import datetime
from pathlib import Path

import psycopg
from psycopg.types.json import Jsonb

from app.domain.signals import InteractionEvent

SCHEMA_SQL = Path(__file__).with_name("schema.sql")


class InteractionTableMissingError(Exception):
    pass


def apply_schema(dsn: str) -> None:
    with psycopg.connect(dsn, autocommit=True) as conn:
        conn.execute(SCHEMA_SQL.read_text())


class PgInteractionReader:
    def __init__(self, dsn: str):
        self._dsn = dsn

    def read_all(self) -> list[InteractionEvent]:
        try:
            with psycopg.connect(self._dsn) as conn:
                rows = conn.execute(
                    "SELECT user_id, restaurant_id, event_type, rating, occurred_at "
                    "FROM interaction"
                ).fetchall()
        except psycopg.errors.UndefinedTable as e:
            raise InteractionTableMissingError(
                "interaction 테이블이 없다: sim_users 적재 먼저 실행할 것"
            ) from e
        return [InteractionEvent(*r) for r in rows]


class PgModelRunRepository:
    def __init__(self, dsn: str):
        self._dsn = dsn

    def insert(
        self, params: dict, trained_at: datetime, metrics: dict | None = None
    ) -> int:
        with psycopg.connect(self._dsn, autocommit=True) as conn:
            row = conn.execute(
                "INSERT INTO model_run (trained_at, params, metrics) "
                "VALUES (%s, %s, %s) RETURNING id",
                (
                    trained_at,
                    Jsonb(params),
                    None if metrics is None else Jsonb(metrics),
                ),
            ).fetchone()
        return row[0]

    def delete(self, run_id: int) -> None:
        with psycopg.connect(self._dsn, autocommit=True) as conn:
            conn.execute("DELETE FROM model_run WHERE id = %s", (run_id,))
