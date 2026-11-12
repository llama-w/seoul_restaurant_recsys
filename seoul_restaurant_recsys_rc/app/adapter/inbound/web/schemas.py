from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator


class ApiResponse[T](BaseModel):
    """공통 응답 래퍼. code는 HTTP 상태코드와 같은 값이다."""

    code: int
    result: T


class ErrorResult(BaseModel):
    errorCode: str
    message: str


class RankRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    candidateIds: Annotated[
        list[Annotated[int, Field(strict=True, gt=0)]], Field(max_length=1000)
    ]

    @field_validator("candidateIds")
    @classmethod
    def no_duplicates(cls, ids: list[int]) -> list[int]:
        if len(set(ids)) != len(ids):
            raise ValueError("duplicate candidate ids")
        return ids


class RankResultBody(BaseModel):
    strategy: Literal["als", "popularity"]
    modelRunId: int | None
    rankedIds: list[int]
