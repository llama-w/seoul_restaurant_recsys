"""오프라인 평가 유스케이스. 쓰기는 마지막 model_run 삽입 한 번뿐이고 Redis 는 쓰지 않는다."""

from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime

import numpy as np

from app.application.port_out.factor_trainer import FactorTrainer
from app.application.port_out.interaction_reader import InteractionReader
from app.application.port_out.model_run_repository import ModelRunRepository
from app.application.port_out.persona_reader import PersonaReader
from app.application.port_out.restaurant_catalog_reader import RestaurantCatalogReader
from app.domain.catalog import Catalog
from app.domain.eval_config import EvalConfig
from app.domain.matrix import build_matrix
from app.domain.metrics import RankingMetrics, average_metrics, ranking_metrics
from app.domain.params import AlsParams, build_run_params
from app.domain.ranking import (
    als_scores_by_rows,
    history_distance_scores,
    popularity_counts,
    popularity_scores,
    rank,
    screen_distance_scores,
)
from app.domain.screens import build_screen_cases
from app.domain.signals import bundle_pairs
from app.domain.split import cold_positive_rate, split_events
from app.domain.taste import (
    category_affinity,
    history_taste,
    popularity_taste,
    taste_metrics,
    taste_users,
)

METHODS = ("als", "popularity", "distance")
LOAD_HINT = "sim_users를 (다시) 적재하세요"


class EvaluationInputError(Exception):
    pass


@dataclass(frozen=True)
class EvalResult:
    run_id: int
    metrics: dict
    params: dict


class EvaluateAlsService:
    def __init__(
        self,
        reader: InteractionReader,
        personas: PersonaReader,
        catalog: RestaurantCatalogReader,
        trainer: FactorTrainer,
        runs: ModelRunRepository,
        libs: dict[str, str],
        now: Callable[[], datetime] = lambda: datetime.now(UTC),
        config: EvalConfig | None = None,
    ):
        self._reader = reader
        self._personas = personas
        self._catalog = catalog
        self._trainer = trainer
        self._runs = runs
        self._libs = libs
        self._now = now
        self._config = config or EvalConfig()

    def run(self, params: AlsParams) -> EvalResult:
        cfg = self._config
        events = self._reader.read_all()
        personas = self._personas.read_all()
        catalog: Catalog = self._catalog.read_all()
        for name, size in (
            ("interaction", len(events)),
            ("sim.persona", len(personas)),
            ("sim.restaurant_ref", len(catalog.restaurant_ids)),
        ):
            if size == 0:
                raise EvaluationInputError(f"{name} 입력이 비어 있다: {LOAD_HINT}")

        split = split_events(events, {int(r) for r in catalog.restaurant_ids}, cfg)
        train_pairs = bundle_pairs(split.train_events)
        if not train_pairs:
            raise EvaluationInputError(f"학습 쌍이 없다: {LOAD_HINT}")
        matrix = build_matrix(train_pairs, params.alpha)
        factors = self._trainer.train(matrix, params)

        user_row = {u: i for i, u in enumerate(matrix.user_ids)}
        item_row = {r: i for i, r in enumerate(matrix.restaurant_ids)}
        seen_by_user: dict[int, set[int]] = {}
        for p in train_pairs:
            seen_by_user.setdefault(p.user_id, set()).add(p.restaurant_id)

        ids = catalog.restaurant_ids
        catalog_rows = np.array([item_row.get(int(r), -1) for r in ids], dtype=np.int64)
        pop_all = popularity_scores(ids, popularity_counts(train_pairs))

        def evaluate(idx, user_id, positives, dist_scores):
            """idx: 후보의 catalog 위치. 세 방법을 같은 후보/규칙으로 순위 매긴다."""
            cands = ids[idx]
            als = als_scores_by_rows(
                factors.user_factors[user_row[user_id]],
                catalog_rows[idx],
                factors.item_factors,
            )
            scores = {"als": als, "popularity": pop_all[idx], "distance": dist_scores}
            return {
                m: ranking_metrics(rank(cands, s)[: cfg.k], positives, cfg.k)
                for m, s in scores.items()
            }

        def summarize(per_method: dict[str, list[RankingMetrics]]) -> dict:
            return {m: average_metrics(per_method[m], cfg.k) for m in METHODS}

        # A. 화면 평가
        cases, skipped = build_screen_cases(
            catalog, split.positives, seen_by_user, params.seed, cfg
        )
        screen_acc: dict[str, list[RankingMetrics]] = {m: [] for m in METHODS}
        for case in cases:
            idx = np.searchsorted(ids, case.candidates)
            dist = screen_distance_scores(
                catalog.lng[idx],
                catalog.lat[idx],
                case.screen.center_lng,
                case.screen.center_lat,
            )
            for m, v in evaluate(idx, case.user_id, case.positives, dist).items():
                screen_acc[m].append(v)

        # B. 전체 평가
        global_acc: dict[str, list[RankingMetrics]] = {m: [] for m in METHODS}
        for user_id in split.eval_users:
            seen = seen_by_user[user_id]
            mask = np.ones(len(ids), dtype=bool)
            mask[np.searchsorted(ids, np.fromiter(seen, dtype=np.int64))] = False
            idx = np.nonzero(mask)[0]
            h_lng, h_lat = catalog.coords(np.fromiter(sorted(seen), dtype=np.int64))
            dist = history_distance_scores(
                catalog.lng[idx], catalog.lat[idx], h_lng, h_lat
            )
            positives = set(split.positives[user_id])
            for m, v in evaluate(idx, user_id, positives, dist).items():
                global_acc[m].append(v)

        metrics = {
            "screen": {
                "n_screens": len(cases),
                "skipped_screens": skipped,
                "n_users": len({c.user_id for c in cases}),
                **summarize(screen_acc),
            },
            "global": {"n_users": len(split.eval_users), **summarize(global_acc)},
            "taste": self._taste(
                personas, matrix, factors, train_pairs, catalog, user_row
            ),
            "data": {
                "train_pairs": len(train_pairs),
                "test_pairs": len(split.test_pairs),
                "eval_users": len(split.eval_users),
                "test_positives": split.test_positive_count,
                "cold_positive_rate": cold_positive_rate(
                    split.positives, {p.restaurant_id for p in train_pairs}
                ),
                "dropped_unknown_restaurant_pairs": split.dropped_unknown_restaurant_pairs,
            },
        }

        run_params = build_run_params(
            params,
            libs=self._libs,
            events=len(events),
            pairs=len(train_pairs),
            users=len(matrix.user_ids),
            items=len(matrix.restaurant_ids),
            first_at=min(e.occurred_at for e in events),
            last_at=max(e.occurred_at for e in events),
        )
        run_params["purpose"] = "evaluation"
        run_params["eval"] = cfg.as_dict()
        run_id = self._runs.insert(run_params, self._now(), metrics)
        return EvalResult(run_id, metrics, run_params)

    def _taste(self, personas, matrix, factors, train_pairs, catalog, user_row) -> dict:
        # 업종 순서: 코드 알파벳순 (jsonb 는 키 순서를 보존하지 않는다). 동점 top1 규칙이 이 순서를 따른다.
        categories = sorted(
            set(catalog.category_codes) | {c for p in personas.values() for c in p}
        )
        cat_index = {c: i for i, c in enumerate(categories)}
        category_of = dict(zip(catalog.restaurant_ids.tolist(), catalog.category_codes))
        users = taste_users(matrix.user_ids, set(personas))
        item_cat = np.array(
            [cat_index[category_of[r]] for r in matrix.restaurant_ids], dtype=np.int64
        )
        rows = [user_row[u] for u in users]
        recovered = category_affinity(
            factors.user_factors[rows], factors.item_factors, item_cat, len(categories)
        )
        truth = np.array(
            [[personas[u].get(c, 0.0) for c in categories] for u in users]
        ).reshape(len(users), len(categories))
        pop_vec = popularity_taste(train_pairs, category_of, categories)
        hist = history_taste(train_pairs, category_of, categories)
        zeros = np.zeros(len(categories))
        popularity = np.tile(pop_vec, (len(users), 1))
        history = np.array([hist.get(u, zeros) for u in users]).reshape(
            len(users), len(categories)
        )
        return {
            "n_users": len(users),
            "als": taste_metrics(recovered, truth),
            "history": taste_metrics(history, truth),
            "popularity": taste_metrics(popularity, truth),
        }
