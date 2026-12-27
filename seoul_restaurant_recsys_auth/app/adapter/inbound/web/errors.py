import logging

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.adapter.inbound.web.request_id import HEADER, request_id_of
from app.adapter.inbound.web.schemas import ApiResponse, ErrorResult
from app.application.errors import (
    AppleReauthRequiredError,
    AppleUnavailableError,
    AuthRequiredError,
    EmailTakenError,
    InvalidAppleCodeError,
    InvalidChallengeError,
    InvalidCredentialsError,
    InvalidKakaoCodeError,
    InvalidKakaoStateError,
    InvalidRefreshTokenError,
    KakaoNotConfiguredError,
    NicknameTakenError,
)
from app.domain.errors import (
    InvalidAppleTokenError,
    InvalidEmailError,
    InvalidNicknameError,
    InvalidPasswordError,
)

logger = logging.getLogger(__name__)

# 예외 타입 → (HTTP 상태, 오류 코드, 메시지). 메시지가 None이면 예외 메시지를 그대로 쓴다
DOMAIN_ERRORS = {
    InvalidEmailError: (400, "AUTH_INVALID_EMAIL", None),
    InvalidPasswordError: (400, "AUTH_INVALID_PASSWORD", None),
    EmailTakenError: (409, "AUTH_EMAIL_TAKEN", "이미 가입된 이메일입니다."),
    InvalidNicknameError: (400, "AUTH_INVALID_NICKNAME", None),
    NicknameTakenError: (409, "AUTH_NICKNAME_TAKEN", "이미 쓰고 있는 닉네임입니다."),
    AuthRequiredError: (401, "AUTH_AUTH_REQUIRED", "로그인이 필요합니다."),
    InvalidCredentialsError: (
        401,
        "AUTH_INVALID_CREDENTIALS",
        "이메일 또는 비밀번호가 올바르지 않습니다.",
    ),
    InvalidRefreshTokenError: (
        401,
        "AUTH_INVALID_REFRESH_TOKEN",
        "리프레시 토큰이 유효하지 않습니다.",
    ),
    InvalidChallengeError: (
        400,
        "AUTH_INVALID_REQUEST",
        "요청 형식이 올바르지 않습니다.",
    ),
    KakaoNotConfiguredError: (
        503,
        "AUTH_KAKAO_NOT_CONFIGURED",
        "카카오 로그인이 설정되지 않았습니다.",
    ),
    InvalidKakaoStateError: (
        400,
        "AUTH_KAKAO_INVALID_STATE",
        "로그인 요청이 만료되었거나 올바르지 않습니다. 다시 시도해 주세요.",
    ),
    InvalidKakaoCodeError: (
        401,
        "AUTH_KAKAO_INVALID_CODE",
        "로그인 코드가 유효하지 않습니다.",
    ),
    InvalidAppleTokenError: (
        401,
        "AUTH_APPLE_INVALID_TOKEN",
        "Apple 로그인 정보가 올바르지 않습니다.",
    ),
    AppleUnavailableError: (
        503,
        "AUTH_APPLE_UNAVAILABLE",
        "지금은 Apple 로그인을 쓸 수 없습니다.",
    ),
    AppleReauthRequiredError: (
        400,
        "AUTH_APPLE_REAUTH_REQUIRED",
        "Apple 로 다시 인증해 주세요.",
    ),
    InvalidAppleCodeError: (
        400,
        "AUTH_APPLE_INVALID_CODE",
        "Apple 인증 코드가 유효하지 않습니다.",
    ),
}

# 본문 형식 오류를 400 AUTH_INVALID_REQUEST 대신 그 경로의 오류로 답한다
BODY_ERRORS = {"/api/v1/auth/apple/token": InvalidAppleTokenError}

HTTP_ERRORS = {
    404: ("AUTH_NOT_FOUND", "요청한 경로를 찾을 수 없습니다."),
    405: ("AUTH_METHOD_NOT_ALLOWED", "허용되지 않는 메서드입니다."),
}


def error_response(
    request: Request, status: int, error_code: str, message: str
) -> JSONResponse:
    body = ApiResponse[ErrorResult](
        code=status, result=ErrorResult(errorCode=error_code, message=message)
    )
    # 최상위(ServerErrorMiddleware)에서 만든 응답은 미들웨어를 거치지 않으므로 헤더를 직접 싣는다
    return JSONResponse(
        body.model_dump(), status_code=status, headers={HEADER: request_id_of(request)}
    )


def register_error_handlers(app: FastAPI) -> None:
    def domain_handler(request: Request, error: Exception) -> JSONResponse:
        status, code, message = DOMAIN_ERRORS[type(error)]
        return error_response(request, status, code, message or str(error))

    for error_type in DOMAIN_ERRORS:
        app.add_exception_handler(error_type, domain_handler)

    @app.exception_handler(RequestValidationError)
    async def validation_handler(request: Request, error: RequestValidationError):
        body_error = BODY_ERRORS.get(request.url.path)
        if body_error:
            return domain_handler(request, body_error())
        return error_response(
            request, 400, "AUTH_INVALID_REQUEST", "요청 형식이 올바르지 않습니다."
        )

    @app.exception_handler(StarletteHTTPException)
    async def http_handler(request: Request, error: StarletteHTTPException):
        code, message = HTTP_ERRORS.get(
            error.status_code, ("AUTH_HTTP_ERROR", "요청을 처리할 수 없습니다.")
        )
        return error_response(request, error.status_code, code, message)

    @app.exception_handler(Exception)
    async def unexpected_handler(request: Request, error: Exception):
        # 원인은 로그에만 남기고 응답에는 내부 정보를 싣지 않는다
        logger.error(
            "unexpected error",
            exc_info=error,
            extra={"requestId": request_id_of(request)},
        )
        return error_response(
            request, 500, "AUTH_INTERNAL_ERROR", "서버 내부 오류가 발생했습니다."
        )
