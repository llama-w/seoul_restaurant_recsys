from uuid import uuid4

from fastapi import Request

HEADER = "X-Request-Id"


def request_id_of(request: Request) -> str:
    """미들웨어가 정해 둔 요청 ID. 미들웨어 이전에 실패한 경우를 대비해 없으면 새로 만든다."""
    request_id = getattr(request.state, "request_id", None)
    if request_id is None:
        request_id = request.state.request_id = str(uuid4())
    return request_id


async def request_id_middleware(request: Request, call_next):
    incoming = (request.headers.get(HEADER) or "").strip()
    request.state.request_id = incoming or str(uuid4())
    response = await call_next(request)
    response.headers[HEADER] = request.state.request_id
    return response
