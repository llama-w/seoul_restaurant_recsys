from collections.abc import Sequence
from typing import Protocol


class VectorStoreUnavailableError(Exception):
    """벡터 저장소 연결 실패/타임아웃."""


class VectorReader(Protocol):
    def current_run_id(self) -> int | None: ...

    def user_vector(self, run_id: int, user_id: int) -> bytes | None: ...

    def item_vectors(self, run_id: int, ids: Sequence[int]) -> list[bytes | None]:
        """ids 와 같은 순서. 없는 음식점은 None."""
        ...
