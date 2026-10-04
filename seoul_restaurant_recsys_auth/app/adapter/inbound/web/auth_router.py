from typing import Annotated

from fastapi import APIRouter, Depends

from app.adapter.inbound.web.dependencies import (
    get_login_use_case,
    get_refresh_use_case,
    get_signup_use_case,
)
from app.adapter.inbound.web.schemas import (
    ApiResponse,
    LoginRequest,
    RefreshRequest,
    SignupRequest,
    SignupResponse,
    TokenResponse,
)
from app.application.port_in.auth import (
    LoginUseCase,
    RefreshUseCase,
    SignupUseCase,
    TokenPair,
)

router = APIRouter(prefix="/api/v1/auth", tags=["auth"])

SignupDep = Annotated[SignupUseCase, Depends(get_signup_use_case)]
LoginDep = Annotated[LoginUseCase, Depends(get_login_use_case)]
RefreshDep = Annotated[RefreshUseCase, Depends(get_refresh_use_case)]


OK = 200
CREATED = 201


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
