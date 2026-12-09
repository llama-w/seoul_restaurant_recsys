from collections.abc import Sequence
from dataclasses import dataclass
from typing import Literal, Protocol


@dataclass(frozen=True)
class RankResult:
    strategy: Literal["als", "popularity"]
    model_run_id: int | None
    ranked_ids: list[int]


class RankCandidatesUseCase(Protocol):
    def rank(self, user_id: int, candidate_ids: Sequence[int]) -> RankResult: ...
