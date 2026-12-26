from typing import Annotated

from fastapi import APIRouter, Depends, Request
from fastapi.responses import RedirectResponse

from app.adapter.inbound.web.dependencies import (
    get_apple_login_use_case,
    get_current_user_id,
    get_delete_account_use_case,
    get_kakao_callback_use_case,
    get_kakao_start_use_case,
    get_kakao_token_use_case,
    get_login_use_case,
    get_logout_use_case,
    get_me_use_case,
    get_refresh_use_case,
    get_signup_use_case,
    get_update_nickname_use_case,
)
from app.adapter.inbound.web.request_id import request_id_of
from app.adapter.inbound.web.schemas import (
    AccountDeletedResponse,
    ApiResponse,
    AppleTokenRequest,
    DeleteMeRequest,
    KakaoTokenRequest,
    LoggedOutResponse,
    LoginRequest,
    MeResponse,
    RefreshRequest,
    SignupRequest,
    SignupResponse,
    TokenResponse,
    UpdateMeRequest,
)
from app.application.port_in.auth import (
    AppleLoginUseCase,
    DeleteAccountUseCase,
    GetMeUseCase,
    KakaoCallbackUseCase,
    KakaoStartUseCase,
    KakaoTokenUseCase,
    LoginUseCase,
    LogoutUseCase,
    RefreshUseCase,
    SignupUseCase,
    TokenPair,
    UpdateNicknameUseCase,
)

router = APIRouter(prefix="/api/v1/auth", tags=["auth"])

SignupDep = Annotated[SignupUseCase, Depends(get_signup_use_case)]
LoginDep = Annotated[LoginUseCase, Depends(get_login_use_case)]
RefreshDep = Annotated[RefreshUseCase, Depends(get_refresh_use_case)]
LogoutDep = Annotated[LogoutUseCase, Depends(get_logout_use_case)]
KakaoStartDep = Annotated[KakaoStartUseCase, Depends(get_kakao_start_use_case)]
KakaoCallbackDep = Annotated[KakaoCallbackUseCase, Depends(get_kakao_callback_use_case)]
KakaoTokenDep = Annotated[KakaoTokenUseCase, Depends(get_kakao_token_use_case)]
AppleLoginDep = Annotated[AppleLoginUseCase, Depends(get_apple_login_use_case)]
GetMeDep = Annotated[GetMeUseCase, Depends(get_me_use_case)]
UpdateNicknameDep = Annotated[
    UpdateNicknameUseCase, Depends(get_update_nickname_use_case)
]
DeleteAccountDep = Annotated[DeleteAccountUseCase, Depends(get_delete_account_use_case)]
UserIdDep = Annotated[int, Depends(get_current_user_id)]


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


@router.post("/logout")
async def logout(
    body: RefreshRequest, use_case: LogoutDep
) -> ApiResponse[LoggedOutResponse]:
    await use_case.execute(body.refreshToken)
    return ApiResponse(code=OK, result=LoggedOutResponse())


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


@router.post("/apple/token")
async def apple_token(
    body: AppleTokenRequest, use_case: AppleLoginDep
) -> ApiResponse[TokenResponse]:
    return to_response(await use_case.execute(body.identityToken, body.nonce))


@router.get("/me")
async def get_me(user_id: UserIdDep, use_case: GetMeDep) -> ApiResponse[MeResponse]:
    return ApiResponse(
        code=OK, result=MeResponse.from_me(await use_case.execute(user_id))
    )


@router.patch("/me")
async def update_me(
    body: UpdateMeRequest, user_id: UserIdDep, use_case: UpdateNicknameDep
) -> ApiResponse[MeResponse]:
    me = await use_case.execute(user_id, body.nickname)
    return ApiResponse(code=OK, result=MeResponse.from_me(me))


@router.delete("/me")
async def delete_me(
    request: Request,
    user_id: UserIdDep,
    use_case: DeleteAccountDep,
    body: DeleteMeRequest | None = None,
) -> ApiResponse[AccountDeletedResponse]:
    apple_code = body.appleAuthorizationCode if body else None
    await use_case.execute(user_id, request_id_of(request), apple_code)
    return ApiResponse(code=OK, result=AccountDeletedResponse(id=user_id))
