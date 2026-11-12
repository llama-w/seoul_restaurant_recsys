import os

from alembic import context
from sqlalchemy import create_engine

from app.core.config import resolve_db_url

config = context.config


def database_url() -> str:
    """alembic.ini/테스트가 정한 URL 이 있으면 그것, 없으면 RC_DB_URL 또는 POSTGRES_* (배치와 같은 규칙)."""
    url = config.get_main_option("sqlalchemy.url") or resolve_db_url(os.environ)
    # 드라이버는 이미 있는 psycopg (동기)
    return url.replace("postgresql://", "postgresql+psycopg://", 1)


def run_migrations() -> None:
    engine = create_engine(database_url())
    with engine.connect() as connection:
        context.configure(connection=connection, target_metadata=None)
        with context.begin_transaction():
            context.run_migrations()
    engine.dispose()


run_migrations()
