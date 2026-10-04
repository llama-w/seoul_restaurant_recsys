from typing import Annotated

from fastapi import APIRouter, Depends

from app.adapter.inbound.web.dependencies import (
    get_login_use_case,
    get_refresh_use_case,
    get_signup_use_case,
)
from app.adapter.inbound.web.schemas import (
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


def to_response(pair: TokenPair) -> TokenResponse:
    return TokenResponse(
        accessToken=pair.access_token,
        refreshToken=pair.refresh_token,
        expiresIn=pair.expires_in,
    )


@router.post("/signup", status_code=201)
async def signup(body: SignupRequest, use_case: SignupDep) -> SignupResponse:
    result = await use_case.execute(body.email, body.password)
    return SignupResponse(id=result.id, email=result.email)


@router.post("/login")
async def login(body: LoginRequest, use_case: LoginDep) -> TokenResponse:
    return to_response(await use_case.execute(body.email, body.password))


@router.post("/refresh")
async def refresh(body: RefreshRequest, use_case: RefreshDep) -> TokenResponse:
    return to_response(await use_case.execute(body.refreshToken))
