from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="AUTH_")

    database_url: str = "postgresql+asyncpg://postgres:postgres@localhost:5432/auth"
    jwt_private_key_path: Path = Path(".keys/private.pem")
    jwt_issuer: str = "tastile-auth"
    access_token_ttl_seconds: int = 900
    refresh_token_ttl_days: int = 14
    # 탈퇴 이벤트 auth.user-deleted 발행 (spec/features/auth-account-deletion.md)
    redis_url: str = "redis://localhost:6379/0"
    user_deletion_relay_interval_seconds: float = 1.0
    # 카카오 로그인 (spec/features/auth-kakao-login.md). 키가 비어 있으면 start 만 503
    kakao_rest_api_key: str = ""
    kakao_client_secret: str = ""
    kakao_redirect_uri: str = "http://localhost:9000/api/v1/auth/kakao/callback"
    # 테스트에서 가짜 카카오 서버로 바꾼다
    kakao_auth_base_url: str = "https://kauth.kakao.com"
    kakao_api_base_url: str = "https://kapi.kakao.com"
    kakao_timeout_seconds: float = 5.0
    # Apple 로그인 (spec/features/auth-apple-login.md). 팀 ID·키 ID·개인키 중 하나라도 비면 Apple 로그인만 503
    apple_bundle_id: str = "com.llamaw.tastile"
    apple_team_id: str = ""
    apple_key_id: str = ""
    apple_private_key: str = ""  # .p8 내용 한 줄, 줄바꿈은 \n
    # 테스트에서 가짜 Apple 서버로 바꾼다
    apple_base_url: str = "https://appleid.apple.com"
    apple_timeout_seconds: float = 5.0
