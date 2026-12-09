from typing import Protocol

import numpy as np


class UserVectorWriter(Protocol):
    def write_user_vector(self, run_id: int, user_id: int, vector: np.ndarray) -> None:
        """run 의 users hash 에 유저 벡터 1개를 덮어쓴다."""
        ...
