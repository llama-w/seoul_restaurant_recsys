from collections.abc import Awaitable, Callable
from typing import Annotated

from fastapi import APIRouter, Depends
from fastapi.responses import JSONResponse

from app.adapter.inbound.web.dependencies import get_readiness_probe

router = APIRouter(prefix="/health", tags=["health"])

ProbeDep = Annotated[Callable[[], Awaitable[bool]], Depends(get_readiness_probe)]


@router.get("/live")
async def live() -> dict[str, str]:
    return {"status": "ok"}


@router.get("/ready")
async def ready(probe: ProbeDep):
    if await probe():
        return {"status": "ok"}
    return JSONResponse({"status": "unavailable"}, status_code=503)
