from typing import Protocol


class PersonaReader(Protocol):
    def read_all(self) -> dict[int, dict[str, float]]:
        """user_id → category_pref (업종 코드 → 가중치)"""
        ...
