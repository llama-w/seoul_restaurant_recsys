import logging

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.adapter.inbound.web.request_id import HEADER, request_id_of
from app.adapter.inbound.web.schemas import ApiResponse, ErrorResult
from app.application.errors import RecommendUnavailableError

logger = logging.getLogger(__name__)

HTTP_ERRORS = {
    404: ("RECOMMEND_NOT_FOUND", "요청한 경로를 찾을 수 없습니다."),
    405: ("RECOMMEND_METHOD_NOT_ALLOWED", "허용되지 않는 메서드입니다."),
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
    @app.exception_handler(RequestValidationError)
    async def validation_handler(request: Request, error: RequestValidationError):
        # 헤더 오류가 하나라도 있으면 유저 ID 오류가 우선이다
        if any(e["loc"] and e["loc"][0] == "header" for e in error.errors()):
            return error_response(
                request,
                400,
                "RECOMMEND_INVALID_USER_ID",
                "X-User-Id는 양의 정수여야 합니다.",
            )
        return error_response(
            request,
            400,
            "RECOMMEND_INVALID_CANDIDATES",
            "candidateIds는 중복 없는 양의 정수 0~1000개여야 합니다.",
        )

    @app.exception_handler(RecommendUnavailableError)
    async def unavailable_handler(request: Request, error: RecommendUnavailableError):
        logger.warning(
            "vector store unavailable",
            extra={"requestId": request_id_of(request), "reason": str(error)},
        )
        return error_response(
            request,
            503,
            "RECOMMEND_UNAVAILABLE",
            "추천 저장소에 연결할 수 없습니다.",
        )

    @app.exception_handler(StarletteHTTPException)
    async def http_handler(request: Request, error: StarletteHTTPException):
        code, message = HTTP_ERRORS.get(
            error.status_code, ("RECOMMEND_HTTP_ERROR", "요청을 처리할 수 없습니다.")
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
            request, 500, "RECOMMEND_INTERNAL_ERROR", "서버 내부 오류가 발생했습니다."
        )
