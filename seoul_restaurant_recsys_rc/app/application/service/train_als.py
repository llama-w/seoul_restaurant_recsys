import time
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime

from app.application.port_out.deleted_users import DeletedUserReader
from app.application.port_out.factor_trainer import FactorTrainer
from app.application.port_out.interaction_reader import InteractionReader
from app.application.port_out.model_run_repository import ModelRunRepository
from app.application.port_out.vector_store import VectorStore
from app.domain.matrix import build_matrix
from app.domain.params import AlsParams, build_run_params
from app.domain.signals import bundle_pairs
from app.domain.vectors import versions_to_delete


class NoInteractionsError(Exception):
    pass


@dataclass(frozen=True)
class TrainResult:
    run_id: int
    users: int
    items: int
    pairs: int
    seconds: float


class TrainAlsService:
    def __init__(
        self,
        reader: InteractionReader,
        trainer: FactorTrainer,
        runs: ModelRunRepository,
        store: VectorStore,
        deleted: DeletedUserReader,
        libs: dict[str, str],
        now: Callable[[], datetime] = lambda: datetime.now(UTC),
    ):
        self._reader = reader
        self._trainer = trainer
        self._runs = runs
        self._store = store
        self._deleted = deleted
        self._libs = libs
        self._now = now

    def run(self, params: AlsParams) -> TrainResult:
        events = self._reader.read_all()
        if not events:
            raise NoInteractionsError("interaction 이 비어 있다 (sim_users 적재 먼저)")

        pairs = bundle_pairs(events)
        if not pairs:
            raise NoInteractionsError("학습할 쌍이 없다 (남은 REVIEW·CLICK·VISIT 없음)")
        matrix = build_matrix(pairs, params.alpha)

        started = time.monotonic()
        factors = self._trainer.train(matrix, params)
        seconds = time.monotonic() - started

        run_params = build_run_params(
            params,
            libs=self._libs,
            events=len(events),
            pairs=len(pairs),
            users=len(matrix.user_ids),
            items=len(matrix.restaurant_ids),
            first_at=min(e.occurred_at for e in events),
            last_at=max(e.occurred_at for e in events),
        )
        run_id = self._runs.insert(run_params, self._now())
        previous = self._store.current_run_id()
        try:
            self._store.write_version(
                run_id,
                matrix.user_ids,
                factors.user_factors,
                matrix.restaurant_ids,
                factors.item_factors,
            )
            counts = self._store.counts(run_id)
            expected = (len(matrix.user_ids), len(matrix.restaurant_ids))
            if counts != expected:
                raise RuntimeError(f"벡터 개수 불일치: 기대 {expected}, 실제 {counts}")
            # 데이터를 읽은 뒤 탈퇴한 유저의 벡터를 뺀다. 벡터를 다 쓴 뒤에 읽어야 그 뒤의 탈퇴는 worker 가 새 run 에서도 지운다
            withdrawn = self._deleted.read_all_deleted() & set(matrix.user_ids)
            self._store.delete_users(run_id, withdrawn)
            self._store.switch_current(run_id)
        except Exception:
            self._runs.delete(run_id)
            self._store.delete_version(run_id)
            raise

        stale = versions_to_delete(self._store.list_versions(), run_id, previous)
        self._store.delete_versions(stale)
        return TrainResult(
            run_id,
            len(matrix.user_ids),
            len(matrix.restaurant_ids),
            len(pairs),
            seconds,
        )
