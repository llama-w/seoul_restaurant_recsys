from dataclasses import dataclass, field
from typing import Protocol

from app.domain.review_event import VisitRatingChanged


@dataclass(frozen=True)
class ApplyResult:
    inserted: bool  # 새로 저장했는지 (False: 이미 처리된 event_id)
    runs: list[int] = field(default_factory=list)  # 유저 벡터를 쓴 run
    pairs: int = 0  # fold-in 에 쓴 (유저, 음식점) 쌍 수 (마지막 run 기준)
    model: bool = (
        True  # 서빙 중인 모델(current + params)이 있었는지. False 면 저장만 했다
    )
    deleted_user: bool = False  # 탈퇴한 유저라 아무것도 하지 않았다
    vector_deleted: bool = (
        False  # fold-in 할 쌍이 없어 모든 run 에서 유저 벡터를 지웠다
    )


class ApplyReviewEventUseCase(Protocol):
    def apply(self, event: VisitRatingChanged) -> ApplyResult: ...
