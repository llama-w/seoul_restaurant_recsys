"""서비스 간 내부 API (contracts/openapi/auth-internal.yml). gateway 에 열지 않는다."""

from typing import Annotated

from fastapi import APIRouter, Depends

from app.adapter.inbound.web.dependencies import get_find_nicknames_use_case
from app.adapter.inbound.web.schemas import (
    ApiResponse,
    NicknamesRequest,
    NicknamesResponse,
)
from app.application.port_in.auth import FindNicknamesUseCase

router = APIRouter(prefix="/internal/v1", tags=["internal"])

FindNicknamesDep = Annotated[FindNicknamesUseCase, Depends(get_find_nicknames_use_case)]


@router.post("/users/nicknames")
async def find_nicknames(
    body: NicknamesRequest, use_case: FindNicknamesDep
) -> ApiResponse[NicknamesResponse]:
    users = await use_case.execute(body.userIds)
    return ApiResponse(code=200, result=NicknamesResponse.from_users(users))
