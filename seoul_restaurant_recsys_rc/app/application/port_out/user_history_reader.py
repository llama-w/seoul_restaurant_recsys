from typing import Protocol

from app.domain.signals import InteractionEvent


class UserHistoryReader(Protocol):
    def read_user(self, user_id: int) -> list[InteractionEvent]:
        """이 유저의 interaction 전체."""
        ...
