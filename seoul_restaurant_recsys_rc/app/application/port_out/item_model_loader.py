from dataclasses import dataclass
from typing import Protocol

import numpy as np


@dataclass(frozen=True)
class ItemModel:
    restaurant_ids: list[int]  # 행 i 의 restaurant_id
    vectors: np.ndarray  # (n × factors) float32


class ItemModelLoader(Protocol):
    def load_items(self, run_id: int) -> ItemModel:
        """run 의 아이템 벡터 전체."""
        ...
