"""(유저, 음식점) 쌍 단위 시간 분할. 컷오프 이후 학습 이벤트는 버린다 (시간 누출 차단)."""

import math
from collections import defaultdict
from dataclasses import dataclass

from app.domain.eval_config import EvalConfig
from app.domain.signals import WEIGHTS, InteractionEvent, PairSignal, bundle_pairs


@dataclass(frozen=True)
class SplitResult:
    train_events: list[InteractionEvent]
    test_pairs: list[PairSignal]
    positives: dict[int, list[int]]  # 평가 유저 → 양성 테스트 음식점 id (오름차순)
    eval_users: list[int]
    test_positive_count: int
    dropped_unknown_restaurant_pairs: int


def is_positive(pair: PairSignal) -> bool:
    """VISIT 또는 REVIEW 가 있고 REVIEW 평점이 3 이상 (학습의 '방문 수준' 규칙과 같음)."""
    if not pair.has_visit:
        return False
    return pair.rating is None or pair.rating > WEIGHTS["low_rating_max"]


def split_events(
    events: list[InteractionEvent],
    known_restaurants: set[int],
    config: EvalConfig,
) -> SplitResult:
    dropped: set[tuple[int, int]] = set()
    by_user: dict[int, dict[int, list[InteractionEvent]]] = defaultdict(
        lambda: defaultdict(list)
    )
    for e in events:
        if e.restaurant_id not in known_restaurants:
            dropped.add((e.user_id, e.restaurant_id))
            continue
        by_user[e.user_id][e.restaurant_id].append(e)

    train_events: list[InteractionEvent] = []
    test_pairs: list[PairSignal] = []
    positives: dict[int, list[int]] = {}

    for user_id in sorted(by_user):
        pairs = by_user[user_id]
        first = {rid: min(e.occurred_at for e in evs) for rid, evs in pairs.items()}
        order = sorted(pairs, key=lambda rid: (first[rid], rid))
        n = len(order)
        if n < config.min_user_pairs:
            for rid in order:
                train_events.extend(pairs[rid])
            continue
        n_test = max(1, math.floor(n * config.test_ratio + 1e-9))
        test_ids, train_ids = order[-n_test:], order[:-n_test]
        cutoff = first[test_ids[0]]
        for rid in train_ids:
            train_events.extend(e for e in pairs[rid] if e.occurred_at <= cutoff)
        user_tests = bundle_pairs([e for rid in test_ids for e in pairs[rid]])
        test_pairs.extend(user_tests)
        pos = sorted(p.restaurant_id for p in user_tests if is_positive(p))
        # 학습 구간의 REVIEW 가 모두 삭제(null)면 학습 행렬에 없는 유저라 평가할 수 없다
        if pos and bundle_pairs([e for rid in train_ids for e in pairs[rid]]):
            positives[user_id] = pos

    return SplitResult(
        train_events=train_events,
        test_pairs=test_pairs,
        positives=positives,
        eval_users=sorted(positives),
        test_positive_count=sum(len(v) for v in positives.values()),
        dropped_unknown_restaurant_pairs=len(dropped),
    )


def cold_positive_rate(
    positives: dict[int, list[int]], train_restaurants: set[int]
) -> float:
    """테스트 양성 중 학습 쌍이 하나도 없는 음식점의 비율."""
    total = sum(len(v) for v in positives.values())
    if total == 0:
        return 0.0
    cold = sum(1 for v in positives.values() for r in v if r not in train_restaurants)
    return cold / total
