import logging
from dataclasses import dataclass

import numpy as np

from app.application.port_in.apply_review_event import ApplyResult
from app.application.port_out.deleted_users import DeletedUserReader
from app.application.port_out.interaction_writer import InteractionWriter
from app.application.port_out.item_model_loader import ItemModelLoader
from app.application.port_out.model_params_reader import ModelParamsReader
from app.application.port_out.user_history_reader import UserHistoryReader
from app.application.port_out.user_vector_deleter import UserVectorDeleter
from app.application.port_out.user_vector_writer import UserVectorWriter
from app.application.port_out.vector_reader import VectorReader
from app.domain.fold_in import fold_in, user_confidences
from app.domain.review_event import VisitRatingChanged

log = logging.getLogger(__name__)

MAX_RUNS_PER_EVENT = 2


@dataclass(frozen=True)
class _LoadedModel:
    run_id: int
    index: dict[int, int]  # restaurant_id → 행
    y: np.ndarray
    yty: np.ndarray
    regularization: float
    alpha: float


class ApplyReviewEventService:
    """반영 별점 이벤트 → interaction 저장 → 서빙 중인 run 에 유저 벡터 fold-in (남은 쌍이 없으면 삭제).
    아이템 모델은 run 별로 한 번만 읽어 메모리에 둔다 (run 이 바뀌면 다시 읽는다)."""

    def __init__(
        self,
        interactions: InteractionWriter,
        history: UserHistoryReader,
        current: VectorReader,
        items: ItemModelLoader,
        params: ModelParamsReader,
        vectors: UserVectorWriter,
        deleted: DeletedUserReader,
        deleter: UserVectorDeleter,
    ):
        self._interactions = interactions
        self._history = history
        self._current = current
        self._items = items
        self._params = params
        self._vectors = vectors
        self._deleted = deleted
        self._deleter = deleter
        self._cached: _LoadedModel | None = None

    def apply(self, event: VisitRatingChanged) -> ApplyResult:
        # worker 가 탈퇴 처리와 이 처리를 동시에 돌리지 않으므로 확인 뒤에 탈퇴가 끼어들지 않는다
        if self._deleted.is_deleted(event.user_id):
            return ApplyResult(inserted=False, deleted_user=True)
        # 중복(이미 저장된 event_id)이어도 계속한다: 저장 후 벡터 쓰기 전에 죽었던 경우를 복구
        inserted = self._interactions.insert_review(event)
        run_id = self._current.current_run_id()
        if run_id is None:
            # 학습 전. 다음 학습이 이 행을 포함한다
            return ApplyResult(inserted, model=False)

        history = self._history.read_user(event.user_id)
        runs: list[int] = []
        pairs = 0
        vector_deleted = False
        for _ in range(MAX_RUNS_PER_EVENT):
            model = self._model(run_id)
            if model is None:
                if not runs:
                    return ApplyResult(inserted, model=False)
                break
            confidences = user_confidences(history, model.index, model.alpha)
            pairs = len(confidences)
            if not confidences:
                # 남은 쌍이 모델에 없다(일기 삭제 포함): 옛 취향 벡터가 남지 않게 지워 popularity 로 돌린다
                for version in self._deleter.list_versions():
                    self._deleter.delete_users(version, [event.user_id])
                vector_deleted = True
                break
            vector = fold_in(
                model.y,
                model.yty,
                [row for row, _ in confidences],
                [c for _, c in confidences],
                model.regularization,
            )
            self._vectors.write_user_vector(run_id, event.user_id, vector)
            runs.append(run_id)
            latest = self._current.current_run_id()
            if latest is None or latest == run_id:
                break
            run_id = latest  # 처리 도중 학습이 전환됨: 새 run 기준으로 한 번 더
        return ApplyResult(inserted, runs, pairs, vector_deleted=vector_deleted)

    def _model(self, run_id: int) -> _LoadedModel | None:
        if self._cached is not None and self._cached.run_id == run_id:
            return self._cached
        params = self._params.read_params(run_id)
        if params is None:
            log.error("model_run %s has no fold-in params; skipping fold-in", run_id)
            return None
        items = self._items.load_items(run_id)
        y = np.asarray(items.vectors, dtype=np.float32)
        self._cached = _LoadedModel(
            run_id=run_id,
            index={rid: i for i, rid in enumerate(items.restaurant_ids)},
            y=y,
            yty=y.T.astype(np.float64) @ y,
            regularization=params.regularization,
            alpha=params.alpha,
        )
        return self._cached
