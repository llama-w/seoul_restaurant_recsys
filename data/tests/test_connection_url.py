from seed_restaurants.db import connection_url


def test_defaults_to_local_compose_database(monkeypatch):
    for key in ("PLACE_DB_URL", "POSTGRES_USER", "POSTGRES_PASSWORD"):
        monkeypatch.delenv(key, raising=False)

    assert connection_url() == "postgresql://postgres:postgres@localhost:5432/place"


def test_uses_postgres_env_variables(monkeypatch):
    monkeypatch.delenv("PLACE_DB_URL", raising=False)
    monkeypatch.setenv("POSTGRES_USER", "u")
    monkeypatch.setenv("POSTGRES_PASSWORD", "p")

    assert connection_url() == "postgresql://u:p@localhost:5432/place"


def test_accepts_jdbc_url_and_drops_query(monkeypatch):
    monkeypatch.setenv(
        "PLACE_DB_URL", "jdbc:postgresql://db:5432/place?currentSchema=place"
    )

    assert connection_url() == "postgresql://db:5432/place"
