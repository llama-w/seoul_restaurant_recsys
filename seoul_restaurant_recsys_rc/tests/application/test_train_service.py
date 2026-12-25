from datetime import UTC, datetime

import numpy as np
import pytest

from app.application.port_out.factor_trainer import Factors
from app.application.service.train_als import NoInteractionsError, TrainAlsService
from app.domain.params import AlsParams
from app.domain.signals import InteractionEvent

T = datetime(2026, 1, 1, tzinfo=UTC)


def events():
    return [
        InteractionEvent(20, 7, "CLICK", None, T),
        InteractionEvent(10, 9, "CLICK", None, T),
        InteractionEvent(10, 7, "VISIT", None, T),
    ]


class Fakes:
    def __init__(self, evs, fail_write=False, previous=8, existing=(3, 5, 8)):
        self.calls: list[str] = []
        self.evs = evs
        self.fail_write = fail_write
        self.previous = previous
        self.existing = set(existing)
        self.written = None
        self.deleted_versions = None
        self.deleted_run = None
        self.cleaned_new = None
        self.withdrawn = set()
        self.removed = None

    # InteractionReader
    def read_all(self):
        self.calls.append("read")
        return self.evs

    # FactorTrainer
    def train(self, matrix, params):
        self.calls.append("train")
        self.matrix = matrix
        f = params.factors
        return Factors(
            user_factors=np.ones((len(matrix.user_ids), f), dtype=np.float32),
            item_factors=np.ones((len(matrix.restaurant_ids), f), dtype=np.float32),
        )

    # ModelRunRepository
    def insert(self, params, trained_at):
        self.calls.append("insert_run")
        self.run_params = params
        return 9

    def delete(self, run_id):
        self.calls.append("delete_run")
        self.deleted_run = run_id

    # VectorStore
    def current_run_id(self):
        self.calls.append("current")
        return self.previous

    def write_version(
        self, run_id, user_ids, user_vectors, restaurant_ids, restaurant_vectors
    ):
        self.calls.append("write")
        if self.fail_write:
            raise RuntimeError("redis down")
        self.written = (run_id, user_ids, restaurant_ids)

    def counts(self, run_id):
        self.calls.append("verify")
        return len(self.written[1]), len(self.written[2])

    # DeletedUserReader
    def read_all_deleted(self):
        self.calls.append("read_deleted")
        return self.withdrawn

    def delete_users(self, run_id, user_ids):
        self.calls.append("delete_users")
        self.removed = (run_id, set(user_ids))

    def switch_current(self, run_id):
        self.calls.append("switch")

    def list_versions(self):
        self.calls.append("list")
        return self.existing | {9}

    def delete_versions(self, run_ids):
        self.calls.append("cleanup")
        self.deleted_versions = set(run_ids)

    def delete_version(self, run_id):
        self.calls.append("cleanup_new")
        self.cleaned_new = run_id


def make(f):
    return TrainAlsService(
        reader=f,
        trainer=f,
        runs=f,
        store=f,
        deleted=f,
        libs={"implicit": "x", "numpy": "y"},
        now=lambda: T,
    )


def test_empty_interactions_error_and_no_writes():
    f = Fakes([])
    with pytest.raises(NoInteractionsError):
        make(f).run(AlsParams())
    assert f.calls == ["read"]


def test_normal_call_order():
    f = Fakes(events())
    result = make(f).run(AlsParams(factors=4))
    order = [c for c in f.calls if c not in ("current", "list")]
    assert order == [
        "read",
        "train",
        "insert_run",
        "write",
        "verify",
        "read_deleted",
        "delete_users",
        "switch",
        "cleanup",
    ]
    assert result.run_id == 9
    assert (result.users, result.items, result.pairs) == (2, 2, 3)
    assert f.deleted_versions == {3, 5}  # 새 9, 직전 8 유지


def test_users_who_withdrew_during_training_are_removed_before_switch():
    f = Fakes(events())
    f.withdrawn = {10, 999}
    make(f).run(AlsParams(factors=4))
    assert f.removed == (9, {10})


def test_vectors_written_with_original_ids():
    f = Fakes(events())
    make(f).run(AlsParams(factors=4))
    run_id, user_ids, restaurant_ids = f.written
    assert run_id == 9
    assert user_ids == [10, 20]
    assert restaurant_ids == [7, 9]


def test_run_params_recorded_with_input_summary():
    f = Fakes(events())
    make(f).run(AlsParams(factors=4))
    assert f.run_params["purpose"] == "serving"
    assert f.run_params["input"]["events"] == 3
    assert f.run_params["input"]["pairs"] == 3


def test_write_failure_rolls_back_without_switch():
    f = Fakes(events(), fail_write=True)
    with pytest.raises(RuntimeError):
        make(f).run(AlsParams(factors=4))
    assert "switch" not in f.calls
    assert f.deleted_run == 9
    assert f.cleaned_new == 9


def test_count_mismatch_rolls_back():
    f = Fakes(events())
    f.counts = lambda run_id: (0, 0)
    with pytest.raises(RuntimeError):
        make(f).run(AlsParams(factors=4))
    assert "switch" not in f.calls
    assert f.deleted_run == 9
    assert f.cleaned_new == 9


def test_only_deleted_reviews_left_stops_before_training():
    fakes = Fakes(
        [
            InteractionEvent(10, 7, "REVIEW", 5, T, 1),
            InteractionEvent(10, 7, "REVIEW", None, T, 2),
        ]
    )

    with pytest.raises(NoInteractionsError):
        make(fakes).run(AlsParams())

    assert fakes.calls == ["read"]
