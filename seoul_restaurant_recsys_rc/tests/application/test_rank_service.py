import numpy as np
import pytest

from app.application.errors import RecommendUnavailableError
from app.application.port_out.vector_reader import VectorStoreUnavailableError
from app.application.service.rank_candidates import RankCandidatesService
from app.domain.vectors import encode_vector


class FakeReader:
    def __init__(self, current=None, user=None, items=None, error=None):
        self.current = current
        self.user = user
        self.items = items or {}
        self.error = error
        self.calls: list[str] = []

    def _maybe_fail(self):
        if self.error:
            raise self.error

    def current_run_id(self):
        self.calls.append("current")
        self._maybe_fail()
        return self.current

    def user_vector(self, run_id, user_id):
        self.calls.append("user")
        self._maybe_fail()
        return self.user

    def item_vectors(self, run_id, ids):
        self.calls.append("items")
        self._maybe_fail()
        return [self.items.get(i) for i in ids]


def vec(*xs):
    return encode_vector(np.array(xs, dtype=np.float32))


def test_no_current_model_is_popularity_without_vector_reads():
    reader = FakeReader(current=None)
    result = RankCandidatesService(reader).rank(1, [3, 1, 2])
    assert (result.strategy, result.model_run_id, result.ranked_ids) == (
        "popularity",
        None,
        [3, 1, 2],
    )
    assert reader.calls == ["current"]


def test_cold_start_user_is_popularity_without_item_read():
    reader = FakeReader(current=7, user=None)
    result = RankCandidatesService(reader).rank(1, [3, 1, 2])
    assert result.strategy == "popularity" and result.model_run_id is None
    assert result.ranked_ids == [3, 1, 2]
    assert "items" not in reader.calls


def test_als_ranks_by_dot_product_and_is_a_permutation():
    reader = FakeReader(
        current=7,
        user=vec(1.0, 0.0),
        items={10: vec(0.1, 0.0), 20: vec(0.9, 0.0), 30: vec(0.5, 0.0)},
    )
    result = RankCandidatesService(reader).rank(1, [10, 20, 30, 40])
    assert result.strategy == "als" and result.model_run_id == 7
    assert result.ranked_ids == [20, 30, 10, 40]  # 40 은 벡터 없음 → 맨 아래
    assert sorted(result.ranked_ids) == [10, 20, 30, 40]


def test_empty_candidates_never_touch_reader():
    reader = FakeReader(current=7, user=vec(1.0))
    result = RankCandidatesService(reader).rank(1, [])
    assert (result.strategy, result.model_run_id, result.ranked_ids) == (
        "popularity",
        None,
        [],
    )
    assert reader.calls == []


@pytest.mark.parametrize("fail_at", ["current", "user", "items"])
def test_store_unavailable_becomes_recommend_unavailable(fail_at):
    class Failing(FakeReader):
        def current_run_id(self):
            if fail_at == "current":
                raise VectorStoreUnavailableError("down")
            return 7

        def user_vector(self, run_id, user_id):
            if fail_at == "user":
                raise VectorStoreUnavailableError("down")
            return vec(1.0)

        def item_vectors(self, run_id, ids):
            raise VectorStoreUnavailableError("down")

    with pytest.raises(RecommendUnavailableError):
        RankCandidatesService(Failing()).rank(1, [1, 2])
