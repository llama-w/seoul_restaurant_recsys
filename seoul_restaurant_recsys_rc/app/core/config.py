from collections.abc import Mapping
from dataclasses import dataclass
from urllib.parse import quote


def resolve_db_url(env: Mapping[str, str]) -> str:
    """RC_DB_URL (JDBC 형식 허용, `?` 이후 제거). 없으면 POSTGRES_* 로 rc DB."""
    url = env.get("RC_DB_URL")
    if url:
        url = url.removeprefix("jdbc:").split("?", 1)[0]
        return url
    user = quote(env.get("POSTGRES_USER", "postgres"), safe="")
    password = quote(env.get("POSTGRES_PASSWORD", "postgres"), safe="")
    host = env.get("POSTGRES_HOST", "localhost")
    port = env.get("POSTGRES_PORT", "5432")
    return f"postgresql://{user}:{password}@{host}:{port}/rc"


def resolve_redis_url(env: Mapping[str, str]) -> str:
    return env.get("REDIS_URL", "redis://localhost:6379/0")


@dataclass(frozen=True)
class Settings:
    redis_url: str = "redis://localhost:6379/0"
    # place 타임아웃(300ms)보다 충분히 작아야 503 이 place 타임아웃보다 먼저 난다
    redis_socket_timeout: float = 0.1

    @classmethod
    def from_env(cls, env: Mapping[str, str]) -> "Settings":
        return cls(redis_url=resolve_redis_url(env))
