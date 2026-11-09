from app.adapter.inbound.batch.config import resolve_db_url, resolve_redis_url


def test_jdbc_url_prefix_and_query_stripped():
    env = {"RC_DB_URL": "jdbc:postgresql://db:5432/rc?user=a&password=b"}
    assert resolve_db_url(env) == "postgresql://db:5432/rc"


def test_plain_url_kept_and_query_stripped():
    assert (
        resolve_db_url({"RC_DB_URL": "postgresql://u:p@h:5432/rc?sslmode=disable"})
        == "postgresql://u:p@h:5432/rc"
    )


def test_fallback_to_postgres_env():
    env = {"POSTGRES_USER": "u", "POSTGRES_PASSWORD": "p"}
    assert resolve_db_url(env) == "postgresql://u:p@localhost:5432/rc"


def test_fallback_defaults():
    assert resolve_db_url({}) == "postgresql://postgres:postgres@localhost:5432/rc"


def test_redis_default_and_override():
    assert resolve_redis_url({}) == "redis://localhost:6379/0"
    assert resolve_redis_url({"REDIS_URL": "redis://r:1/2"}) == "redis://r:1/2"
