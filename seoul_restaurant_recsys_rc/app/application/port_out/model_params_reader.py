from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class FoldInParams:
    regularization: float
    alpha: float


class ModelParamsReader(Protocol):
    def read_params(self, run_id: int) -> FoldInParams | None:
        """model_run.params 의 regularization, alpha. 행이 없거나 값이 없으면 None."""
        ...
