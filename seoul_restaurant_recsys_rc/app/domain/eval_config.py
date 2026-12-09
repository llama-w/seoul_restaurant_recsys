from dataclasses import asdict, dataclass

# 위경도 → km 근사 상수. data/sim_users 이벤트 생성기와 같은 값 (rc 는 data 를 import 할 수 없어 복제).
KM_PER_DEG_LNG = 88.2
KM_PER_DEG_LAT = 111.2


@dataclass(frozen=True)
class EvalConfig:
    """평가 설정은 도메인 상수로 고정하고 model_run.params.eval 에 기록한다."""

    k: int = 10
    test_ratio: float = 0.2
    min_user_pairs: int = 5
    screen_side_km: float = 3.0
    screen_jitter: float = 0.25

    def as_dict(self) -> dict:
        return asdict(self)
