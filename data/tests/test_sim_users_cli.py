from seed_restaurants.db import connection_url


def test_rc_url_accepts_jdbc_and_drops_query(monkeypatch):
    monkeypatch.setenv("RC_DB_URL", "jdbc:postgresql://h:5432/rc?x=y")

    assert connection_url("RC_DB_URL", "rc") == "postgresql://h:5432/rc"


def test_rc_url_defaults_to_postgres_env_and_rc_database(monkeypatch):
    monkeypatch.delenv("RC_DB_URL", raising=False)
    monkeypatch.setenv("POSTGRES_USER", "u")
    monkeypatch.setenv("POSTGRES_PASSWORD", "p")

    assert connection_url("RC_DB_URL", "rc") == "postgresql://u:p@localhost:5432/rc"
