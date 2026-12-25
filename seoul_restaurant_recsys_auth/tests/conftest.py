import time
from pathlib import Path

import pytest
from alembic import command
from alembic.config import Config
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine
from testcontainers.postgres import PostgresContainer

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture(scope="session")
def database_url():
    """Alembic 마이그레이션을 적용한 PostgreSQL 컨테이너의 asyncpg URL."""
    with PostgresContainer("postgres:17-alpine", driver=None) as container:
        url = container.get_connection_url().replace(
            "postgresql://", "postgresql+asyncpg://"
        )
        config = Config(str(ROOT / "alembic.ini"))
        config.set_main_option("script_location", str(ROOT / "migrations"))
        config.set_main_option("sqlalchemy.url", url)
        for _ in range(30):
            try:
                command.upgrade(config, "head")
                break
            except Exception:  # noqa: BLE001 - 컨테이너가 준비될 때까지 재시도
                time.sleep(1)
        else:
            raise RuntimeError(
                "PostgreSQL 컨테이너에 마이그레이션을 적용하지 못했습니다."
            )
        yield url


@pytest.fixture
async def engine(database_url):
    engine = create_async_engine(database_url)
    async with engine.begin() as conn:
        await conn.execute(
            text("TRUNCATE users, user_deletion_outbox RESTART IDENTITY CASCADE")
        )
    yield engine
    await engine.dispose()


@pytest.fixture(scope="session")
def jwt_keys(tmp_path_factory):
    """(개인키 파일 경로, 공개키 PEM) 임시 키쌍."""
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    directory = tmp_path_factory.mktemp("keys")
    private_path = directory / "private.pem"
    private_path.write_bytes(
        key.private_bytes(
            serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8,
            serialization.NoEncryption(),
        )
    )
    public_pem = (
        key.public_key()
        .public_bytes(
            serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo
        )
        .decode()
    )
    return private_path, public_pem
