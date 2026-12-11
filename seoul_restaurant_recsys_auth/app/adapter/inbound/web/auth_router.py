from typing import Annotated

from fastapi import APIRouter, Depends
from fastapi.responses import RedirectResponse

from app.adapter.inbound.web.dependencies import (
    get_kakao_callback_use_case,
    get_kakao_start_use_case,
    get_kakao_token_use_case,
    get_login_use_case,
    get_refresh_use_case,
    get_signup_use_case,
)
from app.adapter.inbound.web.schemas import (
    ApiResponse,
    KakaoTokenRequest,
    LoginRequest,
    RefreshRequest,
    SignupRequest,
    SignupResponse,
    TokenResponse,
)
from app.application.port_in.auth import (
    KakaoCallbackUseCase,
    KakaoStartUseCase,
    KakaoTokenUseCase,
    LoginUseCase,
    RefreshUseCase,
    SignupUseCase,
    TokenPair,
)

router = APIRouter(prefix="/api/v1/auth", tags=["auth"])

SignupDep = Annotated[SignupUseCase, Depends(get_signup_use_case)]
LoginDep = Annotated[LoginUseCase, Depends(get_login_use_case)]
RefreshDep = Annotated[RefreshUseCase, Depends(get_refresh_use_case)]
KakaoStartDep = Annotated[KakaoStartUseCase, Depends(get_kakao_start_use_case)]
KakaoCallbackDep = Annotated[KakaoCallbackUseCase, Depends(get_kakao_callback_use_case)]
KakaoTokenDep = Annotated[KakaoTokenUseCase, Depends(get_kakao_token_use_case)]


OK = 200
CREATED = 201
FOUND = 302


def to_response(pair: TokenPair) -> ApiResponse[TokenResponse]:
    token = TokenResponse(
        accessToken=pair.access_token,
        refreshToken=pair.refresh_token,
        expiresIn=pair.expires_in,
    )
    return ApiResponse(code=OK, result=token)


@router.post("/signup", status_code=CREATED)
async def signup(
    body: SignupRequest, use_case: SignupDep
) -> ApiResponse[SignupResponse]:
    result = await use_case.execute(body.email, body.password)
    return ApiResponse(
        code=CREATED, result=SignupResponse(id=result.id, email=result.email)
    )


@router.post("/login")
async def login(body: LoginRequest, use_case: LoginDep) -> ApiResponse[TokenResponse]:
    return to_response(await use_case.execute(body.email, body.password))


@router.post("/refresh")
async def refresh(
    body: RefreshRequest, use_case: RefreshDep
) -> ApiResponse[TokenResponse]:
    return to_response(await use_case.execute(body.refreshToken))


@router.get("/kakao/start", status_code=FOUND)
async def kakao_start(use_case: KakaoStartDep, challenge: str = "") -> RedirectResponse:
    return RedirectResponse(await use_case.execute(challenge), status_code=FOUND)


@router.get("/kakao/callback", status_code=FOUND)
async def kakao_callback(
    use_case: KakaoCallbackDep,
    code: str | None = None,
    state: str | None = None,
    error: str | None = None,
) -> RedirectResponse:
    return RedirectResponse(
        await use_case.execute(code, state, error), status_code=FOUND
    )


@router.post("/kakao/token")
async def kakao_token(
    body: KakaoTokenRequest, use_case: KakaoTokenDep
) -> ApiResponse[TokenResponse]:
    return to_response(await use_case.execute(body.code, body.verifier))
