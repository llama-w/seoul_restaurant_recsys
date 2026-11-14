from fastapi import APIRouter, Request
from fastapi.responses import JSONResponse

router = APIRouter(prefix="/health", tags=["health"])


@router.get("/live")
def live() -> dict[str, str]:
    return {"status": "ok"}


@router.get("/ready")
def ready(request: Request):
    """Redis PING 만 본다. 서빙 모델 유무는 보지 않는다 (학습 전에도 인기순으로 응답 가능)."""
    try:
        request.app.state.redis.ping()
    except Exception:  # noqa: BLE001 - 어떤 실패든 준비 안 됨으로 본다
        return JSONResponse({"status": "unavailable"}, status_code=503)
    return {"status": "ok"}
