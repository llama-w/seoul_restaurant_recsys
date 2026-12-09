import re
from typing import Annotated

from fastapi import Depends, Header, Request
from pydantic import BeforeValidator

from app.application.port_in.rank_candidates import RankCandidatesUseCase


def get_rank_service(request: Request) -> RankCandidatesUseCase:
    return request.app.state.rank_service


BIGINT_MAX = 9223372036854775807
_POSITIVE_INT = re.compile(r"[1-9][0-9]*")


def _parse_user_id(value: object) -> int:
    """십진 양의 정수 문자열만 받는다 (5.0, 1_0, 공백, 부호, 앞자리 0, bigint 초과는 거부)."""
    if not isinstance(value, str) or not _POSITIVE_INT.fullmatch(value):
        raise ValueError("X-User-Id must be a positive integer")
    user_id = int(value)
    if user_id > BIGINT_MAX:
        raise ValueError("X-User-Id out of range")
    return user_id


UserId = Annotated[int, BeforeValidator(_parse_user_id), Header(alias="X-User-Id")]
RankService = Annotated[RankCandidatesUseCase, Depends(get_rank_service)]
