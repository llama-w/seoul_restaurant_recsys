from dataclasses import dataclass

import numpy as np


@dataclass(frozen=True, eq=False)
class Catalog:
    """sim.restaurant_ref 스냅샷. restaurant_id 오름차순."""

    restaurant_ids: np.ndarray  # int64
    lng: np.ndarray
    lat: np.ndarray
    category_codes: list[str]

    @classmethod
    def from_rows(cls, rows: list[tuple[int, str, float, float]]) -> "Catalog":
        rows = sorted(rows, key=lambda r: r[0])
        return cls(
            restaurant_ids=np.array([r[0] for r in rows], dtype=np.int64),
            lng=np.array([r[2] for r in rows], dtype=np.float64),
            lat=np.array([r[3] for r in rows], dtype=np.float64),
            category_codes=[r[1] for r in rows],
        )

    def coords(self, ids: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        idx = np.searchsorted(self.restaurant_ids, ids)
        return self.lng[idx], self.lat[idx]
