import os


def connection_url(env_var: str = "PLACE_DB_URL", database: str = "place") -> str:
    """env_var(JDBC 형식도 허용) 또는 POSTGRES_* 환경변수에서 접속 URL을 만든다."""
    url = os.environ.get(env_var)
    if url:
        return url.removeprefix("jdbc:").split("?")[0]
    user = os.environ.get("POSTGRES_USER", "postgres")
    password = os.environ.get("POSTGRES_PASSWORD", "postgres")
    return f"postgresql://{user}:{password}@localhost:5432/{database}"
