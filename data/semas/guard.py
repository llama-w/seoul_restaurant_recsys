"""적재 실수 방지 규칙. DB를 모른다."""

MASS_DEACTIVATION_LIMIT = 0.2


def exceeds_mass_deactivation(deactivated: int, previously_active: int) -> bool:
    """이번 적재로 비활성화될 수가 적재 전 활성 수의 20%를 넘는지."""
    return deactivated > previously_active * MASS_DEACTIVATION_LIMIT
