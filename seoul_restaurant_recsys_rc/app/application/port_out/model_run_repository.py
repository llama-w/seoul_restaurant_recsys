from datetime import datetime
from typing import Protocol


class ModelRunRepository(Protocol):
    def insert(
        self, params: dict, trained_at: datetime, metrics: dict | None = None
    ) -> int: ...

    def delete(self, run_id: int) -> None: ...
