from datetime import UTC, datetime
from uuid import UUID, uuid4

import numpy as np

from app.application.port_out.item_model_loader import ItemModel
from app.application.port_out.model_params_reader import FoldInParams
from app.application.service.apply_review_event import ApplyReviewEventService
from app.domain.review_event import VisitRatingChanged
from app.domain.signals import InteractionEvent

T = datetime(2026, 11, 16, 3, 12, 45, tzinfo=UTC)
FACTORS = 4


def event(user_id=42, restaurant_id=913, rating=5, event_id: UUID | None = None):
    return VisitRatingChanged(
        event_id or uuid4(), T, user_id, restaurant_id, rating, "gw-1"
    )


class FakeWriter:
    def __init__(self, inserted=True):
        self.inserted = inserted
        self.calls: list[VisitRatingChanged] = []

    def insert_review(self, e: VisitRatingChanged) -> bool:
        self.calls.append(e)
        return self.inserted


class FakeHistory:
    def __init__(self, events):
        self.events = events
        self.calls = 0

    def read_user(self, user_id: int) -> list[InteractionEvent]:
        self.calls += 1
        return [e for e in self.events if e.user_id == user_id]


class FakeCurrent:
    """current_run_id 를 순서대로 돌려준다. 마지막 값을 계속 반복한다."""

    def __init__(self, *values):
        self.values = list(values)
        self.calls = 0

    def current_run_id(self):
        value = self.values[min(self.calls, len(self.values) - 1)]
        self.calls += 1
        return value


class FakeItems:
    def __init__(self, ids=(913, 914, 915)):
        rng = np.random.default_rng(0)
        self.model = ItemModel(
            list(ids), rng.normal(size=(len(ids), FACTORS)).astype(np.float32)
        )
        self.loads: list[int] = []

    def load_items(self, run_id: int) -> ItemModel:
        self.loads.append(run_id)
        return self.model


DEFAULT_PARAMS = FoldInParams(regularization=0.01, alpha=10.0)


class FakeParams:
    def __init__(self, params=DEFAULT_PARAMS):
        self.params = params

    def read_params(self, run_id: int) -> FoldInParams | None:
        return self.params


class FakeVectors:
    def __init__(self):
        self.writes: list[tuple[int, int, np.ndarray]] = []

    def write_user_vector(self, run_id: int, user_id: int, vector: np.ndarray) -> None:
        self.writes.append((run_id, user_id, vector))


class FakeDeleter:
    def __init__(self, *versions):
        self.versions = set(versions)
        self.calls: list[tuple[int, list[int]]] = []

    def list_versions(self) -> set[int]:
        return self.versions

    def delete_users(self, run_id, user_ids) -> None:
        self.calls.append((run_id, list(user_ids)))


class FakeDeleted:
    def __init__(self, *user_ids):
        self.user_ids = set(user_ids)

    def is_deleted(self, user_id: int) -> bool:
        return user_id in self.user_ids


def review(restaurant_id, user_id=42, rating=5):
    return InteractionEvent(user_id, restaurant_id, "REVIEW", rating, T)


def build(current, history_events=(), writer=None, params=None, items=None, deleted=()):
    parts = {
        "writer": writer or FakeWriter(),
        "history": FakeHistory(list(history_events)),
        "current": current,
        "items": items or FakeItems(),
        "params": params or FakeParams(),
        "vectors": FakeVectors(),
        "deleter": FakeDeleter(6, 7),
    }
    service = ApplyReviewEventService(
        interactions=parts["writer"],
        history=parts["history"],
        current=parts["current"],
        items=parts["items"],
        params=parts["params"],
        vectors=parts["vectors"],
        deleted=FakeDeleted(*deleted),
        deleter=parts["deleter"],
    )
    return service, parts


def test_deleted_user_is_neither_stored_nor_folded_in():
    service, p = build(FakeCurrent(7), [review(913)], deleted=[42])

    result = service.apply(event())

    assert result.deleted_user is True
    assert result.inserted is False
    assert p["writer"].calls == []
    assert p["vectors"].writes == []
    assert p["deleter"].calls == []


def test_no_current_model_only_inserts():
    service, p = build(FakeCurrent(None), [review(913)])

    result = service.apply(event())

    assert len(p["writer"].calls) == 1
    assert p["history"].calls == 0
    assert p["vectors"].writes == []
    assert result.inserted is True
    assert result.runs == []
    assert result.model is False


def test_writes_user_vector_for_current_run():
    service, p = build(FakeCurrent(7), [review(913), review(914, rating=4)])

    result = service.apply(event())

    [(run_id, user_id, vector)] = p["vectors"].writes
    assert (run_id, user_id) == (7, 42)
    assert vector.shape == (FACTORS,)
    assert vector.dtype == np.float32
    assert result.runs == [7]
    assert result.pairs == 2
    assert result.model is True


def test_duplicate_insert_still_folds_in():
    service, p = build(FakeCurrent(7), [review(913)], writer=FakeWriter(inserted=False))

    result = service.apply(event())

    assert result.inserted is False
    assert len(p["vectors"].writes) == 1


def test_history_without_model_restaurants_writes_nothing():
    service, p = build(FakeCurrent(7), [review(999)])

    result = service.apply(event(restaurant_id=999))

    assert p["vectors"].writes == []
    assert result.pairs == 0
    assert result.vector_deleted is True


def test_null_rating_removing_last_review_deletes_vector():
    history = [
        InteractionEvent(42, 913, "REVIEW", 5, T, 1),
        InteractionEvent(42, 913, "REVIEW", None, T, 2),
    ]
    service, p = build(FakeCurrent(7), history)

    result = service.apply(event(rating=None))

    assert sorted(p["deleter"].calls) == [(6, [42]), (7, [42])]
    assert p["vectors"].writes == []
    assert result.vector_deleted is True
    assert result.pairs == 0


def test_null_rating_with_other_reviews_left_recomputes_vector():
    history = [
        InteractionEvent(42, 913, "REVIEW", None, T, 2),
        review(914),
    ]
    service, p = build(FakeCurrent(7), history)

    result = service.apply(event(rating=None))

    assert len(p["vectors"].writes) == 1
    assert p["deleter"].calls == []
    assert result.vector_deleted is False
    assert result.pairs == 1


def test_switch_during_processing_recomputes_for_new_run():
    service, p = build(FakeCurrent(7, 8, 8), [review(913)])

    result = service.apply(event())

    assert [w[0] for w in p["vectors"].writes] == [7, 8]
    assert p["items"].loads == [7, 8]
    assert result.runs == [7, 8]


def test_switch_retries_at_most_twice():
    service, p = build(FakeCurrent(7, 8, 9, 10), [review(913)])

    result = service.apply(event())

    assert [w[0] for w in p["vectors"].writes] == [7, 8]
    assert result.runs == [7, 8]


def test_item_model_is_cached_per_run():
    current = FakeCurrent(7)
    service, p = build(current, [review(913)])

    service.apply(event())
    service.apply(event())
    assert p["items"].loads == [7]

    current.values = [8]
    current.calls = 0
    service.apply(event())
    assert p["items"].loads == [7, 8]


def test_missing_model_run_params_only_inserts():
    service, p = build(FakeCurrent(7), [review(913)], params=FakeParams(None))

    result = service.apply(event())

    assert len(p["writer"].calls) == 1
    assert p["vectors"].writes == []
    assert result.runs == []
    assert result.model is False


def test_vector_matches_domain_fold_in():
    from app.domain.fold_in import fold_in

    items = FakeItems()
    service, p = build(FakeCurrent(7), [review(914, rating=5)], items=items)

    service.apply(event(restaurant_id=914))

    y = items.model.vectors
    expected = fold_in(y, y.T @ y, [1], [1 + 10 * 9], 0.01)
    np.testing.assert_allclose(p["vectors"].writes[0][2], expected, rtol=1e-6)
