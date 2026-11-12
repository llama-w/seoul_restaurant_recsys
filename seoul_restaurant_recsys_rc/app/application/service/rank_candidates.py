from collections.abc import Sequence

from app.application.errors import RecommendUnavailableError
from app.application.port_in.rank_candidates import RankResult
from app.application.port_out.vector_reader import (
    VectorReader,
    VectorStoreUnavailableError,
)
from app.domain.rank_stable import rank_stable, score_items


class RankCandidatesService:
    def __init__(self, reader: VectorReader):
        self._reader = reader

    def rank(self, user_id: int, candidate_ids: Sequence[int]) -> RankResult:
        candidates = list(candidate_ids)
        if not candidates:
            return RankResult("popularity", None, [])
        try:
            run_id = self._reader.current_run_id()
            if run_id is None:
                return RankResult("popularity", None, candidates)
            user_vector = self._reader.user_vector(run_id, user_id)
            if user_vector is None:
                return RankResult("popularity", None, candidates)
            item_vectors = self._reader.item_vectors(run_id, candidates)
        except VectorStoreUnavailableError as e:
            raise RecommendUnavailableError(str(e)) from e
        scores = score_items(user_vector, item_vectors)
        return RankResult("als", run_id, rank_stable(candidates, scores))
