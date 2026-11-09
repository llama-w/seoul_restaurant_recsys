"""화면 평가: 양성 음식점 근처에 결정적으로 흔든 정사각형 화면을 만든다."""

from dataclasses import dataclass

import numpy as np

from app.domain.catalog import Catalog
from app.domain.eval_config import KM_PER_DEG_LAT, KM_PER_DEG_LNG, EvalConfig
from app.domain.ranking import candidates_excluding


@dataclass(frozen=True)
class Screen:
    center_lng: float
    center_lat: float
    half_side_km: float

    def contains(self, lng: np.ndarray, lat: np.ndarray) -> np.ndarray:
        dx = np.abs(np.asarray(lng) - self.center_lng) * KM_PER_DEG_LNG
        dy = np.abs(np.asarray(lat) - self.center_lat) * KM_PER_DEG_LAT
        return (dx <= self.half_side_km) & (dy <= self.half_side_km)


@dataclass(frozen=True, eq=False)
class ScreenCase:
    user_id: int
    restaurant_id: int
    screen: Screen
    candidates: np.ndarray  # restaurant_id 오름차순
    positives: set[int]


def make_screen(
    seed: int,
    user_id: int,
    restaurant_id: int,
    lng: float,
    lat: float,
    config: EvalConfig,
) -> Screen:
    rng = np.random.default_rng([seed, user_id, restaurant_id])
    max_km = config.screen_jitter * config.screen_side_km
    off_x_km, off_y_km = rng.uniform(-max_km, max_km, size=2)
    return Screen(
        center_lng=lng + off_x_km / KM_PER_DEG_LNG,
        center_lat=lat + off_y_km / KM_PER_DEG_LAT,
        half_side_km=config.screen_side_km / 2,
    )


def build_screen_cases(
    catalog: Catalog,
    positives_by_user: dict[int, list[int]],
    seen_by_user: dict[int, set[int]],
    seed: int,
    config: EvalConfig,
) -> tuple[list[ScreenCase], int]:
    """양성 테스트 쌍마다 화면 하나. 후보가 k 개 미만이면 건너뛰고 건수를 센다."""
    cases: list[ScreenCase] = []
    skipped = 0
    for user_id in sorted(positives_by_user):
        seen = seen_by_user.get(user_id, set())
        pos_ids = np.array(positives_by_user[user_id], dtype=np.int64)
        pos_lng, pos_lat = catalog.coords(pos_ids)
        candidate_pool = candidates_excluding(catalog.restaurant_ids, seen)
        pool_lng, pool_lat = catalog.coords(candidate_pool)
        for i, rid in enumerate(pos_ids.tolist()):
            screen = make_screen(
                seed, user_id, rid, float(pos_lng[i]), float(pos_lat[i]), config
            )
            candidates = candidate_pool[screen.contains(pool_lng, pool_lat)]
            if len(candidates) < config.k:
                skipped += 1
                continue
            inside = screen.contains(pos_lng, pos_lat)
            positives = {int(r) for r in pos_ids[inside]}
            cases.append(ScreenCase(user_id, rid, screen, candidates, positives))
    return cases, skipped
