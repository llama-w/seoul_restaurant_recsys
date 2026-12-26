from datetime import datetime

import psycopg
from psycopg.types.json import Jsonb

from app.application.port_out.model_params_reader import FoldInParams
from app.domain.review_event import VisitRatingChanged
from app.domain.signals import InteractionEvent

HINT = "`alembic upgrade head` 먼저 실행할 것"


class InteractionTableMissingError(Exception):
    pass


class SchemaNotMigratedError(Exception):
    pass


def require_tables(dsn: str) -> None:
    """rc 테이블은 Alembic 이 만든다. 긴 학습을 시작하기 전에 없으면 안내하고 멈춘다."""
    with psycopg.connect(dsn) as conn:
        for table in ("interaction", "model_run", "deleted_user"):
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
                    "SELECT user_id, restaurant_id, event_type, rating, occurred_at, id "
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


class PgInteractionWriter:
    def __init__(self, dsn: str):
        self._dsn = dsn

    def insert_review(self, event: VisitRatingChanged) -> bool:
        with psycopg.connect(self._dsn, autocommit=True) as conn:
            row = conn.execute(
                "INSERT INTO interaction "
                "(user_id, restaurant_id, event_type, rating, occurred_at, event_id) "
                "VALUES (%s, %s, 'REVIEW', %s, %s, %s) "
                "ON CONFLICT (event_id) DO NOTHING RETURNING id",
                (
                    event.user_id,
                    event.restaurant_id,
                    event.rating,
                    event.occurred_at,
                    event.event_id,
                ),
            ).fetchone()
        return row is not None


class PgUserHistoryReader:
    def __init__(self, dsn: str):
        self._dsn = dsn

    def read_user(self, user_id: int) -> list[InteractionEvent]:
        with psycopg.connect(self._dsn) as conn:
            rows = conn.execute(
                "SELECT user_id, restaurant_id, event_type, rating, occurred_at, id "
                "FROM interaction WHERE user_id = %s",
                (user_id,),
            ).fetchall()
        return [InteractionEvent(*r) for r in rows]


class PgModelParamsReader:
    def __init__(self, dsn: str):
        self._dsn = dsn

    def read_params(self, run_id: int) -> FoldInParams | None:
        with psycopg.connect(self._dsn) as conn:
            row = conn.execute(
                "SELECT params->'regularization', params->'alpha' "
                "FROM model_run WHERE id = %s",
                (run_id,),
            ).fetchone()
        if row is None or row[0] is None or row[1] is None:
            return None
        return FoldInParams(regularization=float(row[0]), alpha=float(row[1]))


class PgDeletedUsers:
    def __init__(self, dsn: str):
        self._dsn = dsn

    def delete_user(self, user_id: int) -> None:
        with psycopg.connect(self._dsn) as conn:  # 블록이 한 트랜잭션
            conn.execute(
                "INSERT INTO deleted_user (user_id) VALUES (%s) ON CONFLICT DO NOTHING",
                (user_id,),
            )
            conn.execute("DELETE FROM interaction WHERE user_id = %s", (user_id,))

    def is_deleted(self, user_id: int) -> bool:
        with psycopg.connect(self._dsn) as conn:
            return conn.execute(
                "SELECT EXISTS (SELECT 1 FROM deleted_user WHERE user_id = %s)",
                (user_id,),
            ).fetchone()[0]

    def read_all_deleted(self) -> set[int]:
        with psycopg.connect(self._dsn) as conn:
            return {r[0] for r in conn.execute("SELECT user_id FROM deleted_user")}
