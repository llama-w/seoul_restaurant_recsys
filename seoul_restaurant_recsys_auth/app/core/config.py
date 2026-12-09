from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="AUTH_")

    database_url: str = "postgresql+asyncpg://postgres:postgres@localhost:5432/auth"
    jwt_private_key_path: Path = Path(".keys/private.pem")
    jwt_issuer: str = "tastile-auth"
    access_token_ttl_seconds: int = 900
    refresh_token_ttl_days: int = 14
