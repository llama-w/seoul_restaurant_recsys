from typing import Protocol

from app.domain.review_event import VisitRatingChanged


class InteractionWriter(Protocol):
    def insert_review(self, event: VisitRatingChanged) -> bool:
        """REVIEW 행을 넣는다. 같은 event_id 가 이미 있으면 넣지 않고 False."""
        ...
