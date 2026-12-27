import re
from collections.abc import AsyncIterator, Awaitable, Callable
from datetime import timedelta
from typing import Annotated

from fastapi import Depends, Request
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.adapter.inbound.web.request_id import USER_ID_HEADER
from app.adapter.outbound.persistence.oauth_attempt_repository import (
    SqlOAuthAttemptRepository,
)
from app.adapter.outbound.persistence.refresh_token_repository import (
    SqlRefreshTokenRepository,
)
from app.adapter.outbound.persistence.user_deletion_outbox_repository import (
    SqlUserDeletionOutboxRepository,
)
from app.adapter.outbound.persistence.user_identity_repository import (
    SqlUserIdentityRepository,
)
from app.adapter.outbound.persistence.user_repository import SqlUserRepository
from app.adapter.outbound.security.jwt_issuer import JwtTokenIssuer
from app.adapter.outbound.system_clock import SystemClock
from app.application.errors import AuthRequiredError
from app.application.port_in.auth import (
    AppleLoginUseCase,
    DeleteAccountUseCase,
    FindNicknamesUseCase,
    GetMeUseCase,
    KakaoCallbackUseCase,
    KakaoStartUseCase,
    KakaoTokenUseCase,
    LoginUseCase,
    LogoutUseCase,
    RefreshUseCase,
    SignupUseCase,
    UpdateNicknameUseCase,
)
from app.application.service.apple_login import AppleLoginService
from app.application.service.delete_account import DeleteAccountService
from app.application.service.kakao_login import (
    KakaoCallbackService,
    KakaoStartService,
    KakaoTokenService,
)
from app.application.service.login import LoginService
from app.application.service.logout import LogoutService
from app.application.service.me import GetMeService, UpdateNicknameService
from app.application.service.nicknames import FindNicknamesService
from app.application.service.refresh import RefreshService
from app.application.service.signup import SignupService
from app.core.config import Settings


def get_settings(request: Request) -> Settings:
    return request.app.state.settings


async def get_session(request: Request) -> AsyncIterator[AsyncSession]:
    """요청당 하나의 트랜잭션. 정상 종료하면 커밋하고 예외가 나면 롤백한다.

    scope="function" 이라 커밋은 응답을 보내기 전에 끝난다: 성공 응답을 받은 앱이 곧바로 다음 요청
    (가입 → 로그인, 카카오 302 → token)을 보내도 저장이 보이고, 커밋이 실패하면 성공 응답 대신 500 이 나간다.
    """
    async with request.app.state.session_factory() as session:
        try:
            yield session
            await session.commit()
        except BaseException:
            await session.rollback()
            raise


SessionDep = Annotated[AsyncSession, Depends(get_session, scope="function")]
SettingsDep = Annotated[Settings, Depends(get_settings)]


def get_token_issuer(request: Request) -> JwtTokenIssuer:
    state = request.app.state
    if getattr(state, "token_issuer", None) is None:  # 키 파일은 처음 필요할 때 읽는다
        settings: Settings = state.settings
        state.token_issuer = JwtTokenIssuer(
            settings.jwt_private_key_path.read_text(),
            settings.jwt_issuer,
            settings.access_token_ttl_seconds,
            SystemClock(),
        )
    return state.token_issuer


IssuerDep = Annotated[JwtTokenIssuer, Depends(get_token_issuer)]


def get_signup_use_case(request: Request, session: SessionDep) -> SignupUseCase:
    return SignupService(SqlUserRepository(session), request.app.state.hasher)


def get_login_use_case(
    request: Request,
    session: SessionDep,
    issuer: IssuerDep,
    settings: SettingsDep,
) -> LoginUseCase:
    return LoginService(
        SqlUserRepository(session),
        SqlRefreshTokenRepository(session),
        request.app.state.hasher,
        issuer,
        SystemClock(),
        timedelta(days=settings.refresh_token_ttl_days),
    )


def get_refresh_use_case(
    session: SessionDep,
    issuer: IssuerDep,
    settings: SettingsDep,
) -> RefreshUseCase:
    return RefreshService(
        SqlRefreshTokenRepository(session),
        issuer,
        SystemClock(),
        timedelta(days=settings.refresh_token_ttl_days),
    )


def get_logout_use_case(session: SessionDep) -> LogoutUseCase:
    return LogoutService(SqlRefreshTokenRepository(session), SystemClock())


def get_readiness_probe(request: Request) -> Callable[[], Awaitable[bool]]:
    async def probe() -> bool:
        try:
            async with request.app.state.engine.connect() as connection:
                await connection.execute(text("SELECT 1"))
            return True
        except Exception:  # noqa: BLE001 - 어떤 실패든 준비되지 않은 상태로 본다
            return False

    return probe


def get_kakao_start_use_case(
    request: Request, session: SessionDep
) -> KakaoStartUseCase:
    return KakaoStartService(
        request.app.state.kakao_client,
        SqlOAuthAttemptRepository(session),
        SystemClock(),
    )


def get_kakao_callback_use_case(
    request: Request, session: SessionDep
) -> KakaoCallbackUseCase:
    return KakaoCallbackService(
        request.app.state.kakao_client,
        SqlOAuthAttemptRepository(session),
        SqlUserIdentityRepository(session),
        SystemClock(),
    )


def get_kakao_token_use_case(
    session: SessionDep,
    issuer: IssuerDep,
    settings: SettingsDep,
) -> KakaoTokenUseCase:
    return KakaoTokenService(
        SqlOAuthAttemptRepository(session),
        SqlRefreshTokenRepository(session),
        issuer,
        SystemClock(),
        timedelta(days=settings.refresh_token_ttl_days),
    )


def get_apple_login_use_case(
    request: Request,
    session: SessionDep,
    issuer: IssuerDep,
    settings: SettingsDep,
) -> AppleLoginUseCase:
    return AppleLoginService(
        request.app.state.apple_client,
        SqlUserIdentityRepository(session),
        SqlRefreshTokenRepository(session),
        issuer,
        SystemClock(),
        timedelta(days=settings.refresh_token_ttl_days),
        settings.apple_bundle_id,
    )


_USER_ID_PATTERN = re.compile(r"^[1-9][0-9]{0,18}$")


def get_current_user_id(request: Request) -> int:
    """gateway 가 토큰의 sub 로 넣는 X-User-Id. 없거나 형식이 다르면 401 (gateway 와 같은 규칙)."""
    raw = request.headers.get(USER_ID_HEADER, "")
    if not _USER_ID_PATTERN.match(raw):
        raise AuthRequiredError
    return int(raw)


def get_me_use_case(session: SessionDep) -> GetMeUseCase:
    return GetMeService(SqlUserRepository(session))


def get_update_nickname_use_case(session: SessionDep) -> UpdateNicknameUseCase:
    return UpdateNicknameService(SqlUserRepository(session))


def get_delete_account_use_case(
    request: Request, session: SessionDep
) -> DeleteAccountUseCase:
    return DeleteAccountService(
        SqlUserRepository(session),
        SqlUserIdentityRepository(session),
        request.app.state.apple_client,
        SqlUserDeletionOutboxRepository(session),
        SystemClock(),
    )


def get_find_nicknames_use_case(session: SessionDep) -> FindNicknamesUseCase:
    return FindNicknamesService(SqlUserRepository(session))
