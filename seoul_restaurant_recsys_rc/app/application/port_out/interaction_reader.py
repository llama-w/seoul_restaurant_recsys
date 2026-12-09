from typing import Protocol

from app.domain.signals import InteractionEvent


class InteractionReader(Protocol):
    def read_all(self) -> list[InteractionEvent]: ...
