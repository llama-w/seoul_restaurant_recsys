from datetime import datetime

import psycopg
from psycopg.types.json import Jsonb

from app.domain.signals import InteractionEvent

HINT = "`alembic upgrade head` 먼저 실행할 것"


class InteractionTableMissingError(Exception):
    pass


class SchemaNotMigratedError(Exception):
    pass


def require_tables(dsn: str) -> None:
    """rc 테이블은 Alembic 이 만든다. 긴 학습을 시작하기 전에 없으면 안내하고 멈춘다."""
    with psycopg.connect(dsn) as conn:
        for table in ("interaction", "model_run"):
            if (
                conn.execute("SELECT to_regclass(%s)", (f"public.{table}",)).fetchone()[
                    0
                ]
                is None
            ):
                raise SchemaNotMigratedError(f"{table} 테이블이 없다: {HINT}")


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
                f"interaction 테이블이 없다: {HINT}"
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
