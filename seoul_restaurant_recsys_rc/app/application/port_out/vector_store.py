from collections.abc import Collection
from typing import Protocol

import numpy as np


class VectorStore(Protocol):
    def current_run_id(self) -> int | None: ...

    def write_version(
        self,
        run_id: int,
        user_ids: list[int],
        user_vectors: np.ndarray,
        restaurant_ids: list[int],
        restaurant_vectors: np.ndarray,
    ) -> None: ...

    def counts(self, run_id: int) -> tuple[int, int]:
        """(유저 hash 크기, 음식점 hash 크기)"""
        ...

    def delete_users(self, run_id: int, user_ids: Collection[int]) -> None: ...

    def switch_current(self, run_id: int) -> None: ...

    def list_versions(self) -> set[int]: ...

    def delete_versions(self, run_ids: set[int]) -> None: ...

    def delete_version(self, run_id: int) -> None: ...
