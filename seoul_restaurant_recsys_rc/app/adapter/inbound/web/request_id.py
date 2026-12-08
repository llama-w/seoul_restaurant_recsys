import time
from uuid import uuid4

from fastapi import Request

from app.core.logging import REQUEST_ID, log_request_completed

HEADER = "X-Request-Id"
USER_ID_HEADER = "X-User-Id"


def request_id_of(request: Request) -> str:
    """미들웨어가 정해 둔 요청 ID. 미들웨어 이전에 실패한 경우를 대비해 없으면 새로 만든다."""
    request_id = getattr(request.state, "request_id", None)
    if request_id is None:
        request_id = request.state.request_id = str(uuid4())
    return request_id


async def request_id_middleware(request: Request, call_next):
    """요청 ID 를 정해 로그 문맥(contextvar)과 응답 헤더에 싣고, 응답 뒤 요청 완료 로그를 남긴다."""
    started = time.perf_counter()
    incoming = (request.headers.get(HEADER) or "").strip()
    request_id = request.state.request_id = incoming or str(uuid4())
    token = REQUEST_ID.set(request_id)
    status = 500  # 처리되지 않은 예외는 바깥 핸들러가 500 으로 응답한다
    try:
        response = await call_next(request)
        status = response.status_code
        response.headers[HEADER] = request_id
        return response
    finally:
        log_request_completed(
            request.method,
            request.url.path,
            status,
            started,
            user_id=request.headers.get(USER_ID_HEADER),
        )
        REQUEST_ID.reset(token)
