from dataclasses import dataclass
from typing import Protocol

import numpy as np

from app.domain.matrix import InteractionMatrix
from app.domain.params import AlsParams


@dataclass(frozen=True)
class Factors:
    user_factors: np.ndarray  # (유저 수, factors) float32, 행 순서 = matrix.user_ids
    item_factors: (
        np.ndarray
    )  # (음식점 수, factors) float32, 행 순서 = matrix.restaurant_ids


class FactorTrainer(Protocol):
    def train(self, matrix: InteractionMatrix, params: AlsParams) -> Factors: ...
