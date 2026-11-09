import copy
import math
from dataclasses import dataclass
from datetime import datetime

from app.domain.signals import WEIGHTS


@dataclass(frozen=True)
class AlsParams:
    factors: int = 64
    regularization: float = 0.01
    iterations: int = 15
    alpha: float = 10
    seed: int = 42

    def __post_init__(self):
        if self.factors < 1:
            raise ValueError("factors must be >= 1")
        if self.iterations < 1:
            raise ValueError("iterations must be >= 1")
        if not math.isfinite(self.regularization) or self.regularization < 0:
            raise ValueError("regularization must be finite and >= 0")
        if not math.isfinite(self.alpha) or self.alpha <= 0:
            raise ValueError("alpha must be finite and > 0")


def build_run_params(
    p: AlsParams,
    *,
    libs: dict[str, str],
    events: int,
    pairs: int,
    users: int,
    items: int,
    first_at: datetime,
    last_at: datetime,
) -> dict:
    return {
        "purpose": "serving",
        "factors": p.factors,
        "regularization": p.regularization,
        "iterations": p.iterations,
        "alpha": p.alpha,
        "seed": p.seed,
        "weights": copy.deepcopy(WEIGHTS),
        "libs": libs,
        "input": {
            "events": events,
            "pairs": pairs,
            "users": users,
            "items": items,
            "first_at": first_at.isoformat(),
            "last_at": last_at.isoformat(),
        },
    }
