from typing import Annotated

from pydantic import BaseModel, Field, StrictInt, StrictStr

from app.application.port_in.auth import Me


class ApiResponse[T](BaseModel):
    """공통 응답 래퍼. code는 HTTP 상태코드와 같은 값이다."""

    code: int
    result: T


class ErrorResult(BaseModel):
    errorCode: str
    message: str


class SignupRequest(BaseModel):
    email: str
    password: str


class LoginRequest(BaseModel):
    email: str
    password: str


class RefreshRequest(BaseModel):
    refreshToken: str


class KakaoTokenRequest(BaseModel):
    code: str
    verifier: str


class AppleTokenRequest(BaseModel):
    identityToken: str
    nonce: str


class DeleteMeRequest(BaseModel):
    appleAuthorizationCode: str | None = None


class SignupResponse(BaseModel):
    id: int
    email: str


class TokenResponse(BaseModel):
    accessToken: str
    refreshToken: str
    tokenType: str = "Bearer"
    expiresIn: int


class UpdateMeRequest(BaseModel):
    nickname: StrictStr


class MeResponse(BaseModel):
    id: int
    nickname: str

    @classmethod
    def from_me(cls, me: Me) -> "MeResponse":
        return cls(id=me.id, nickname=me.nickname)


class LoggedOutResponse(BaseModel):
    loggedOut: bool = True


class AccountDeletedResponse(BaseModel):
    id: int
    deleted: bool = True


class NicknamesRequest(BaseModel):
    userIds: list[Annotated[StrictInt, Field(gt=0, le=2**63 - 1)]] = Field(
        max_length=50
    )


class NicknamesResponse(BaseModel):
    items: list[MeResponse]

    @classmethod
    def from_users(cls, users: list[Me]) -> "NicknamesResponse":
        return cls(items=[MeResponse.from_me(user) for user in users])
