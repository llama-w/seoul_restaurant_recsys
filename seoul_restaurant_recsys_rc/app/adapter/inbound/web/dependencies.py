from typing import Annotated

from fastapi import Depends, Header, Request

from app.application.port_in.rank_candidates import RankCandidatesUseCase


def get_rank_service(request: Request) -> RankCandidatesUseCase:
    return request.app.state.rank_service


UserId = Annotated[int, Header(alias="X-User-Id", gt=0)]
RankService = Annotated[RankCandidatesUseCase, Depends(get_rank_service)]
