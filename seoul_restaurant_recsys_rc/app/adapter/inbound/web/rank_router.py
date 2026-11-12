from fastapi import APIRouter

from app.adapter.inbound.web.dependencies import RankService, UserId
from app.adapter.inbound.web.schemas import ApiResponse, RankRequest, RankResultBody

router = APIRouter(prefix="/internal/v1", tags=["rank"])


# 내적은 CPU 연산이라 async def 가 아닌 def 로 두어 스레드풀에서 실행한다
@router.post("/rank")
def rank_candidates(
    body: RankRequest, user_id: UserId, service: RankService
) -> ApiResponse[RankResultBody]:
    result = service.rank(user_id, body.candidateIds)
    return ApiResponse[RankResultBody](
        code=200,
        result=RankResultBody(
            strategy=result.strategy,
            modelRunId=result.model_run_id,
            rankedIds=result.ranked_ids,
        ),
    )
