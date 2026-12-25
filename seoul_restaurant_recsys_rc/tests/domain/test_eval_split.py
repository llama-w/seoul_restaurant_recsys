import random
from datetime import UTC, datetime, timedelta

from app.domain.eval_config import EvalConfig
from app.domain.signals import InteractionEvent, bundle_pairs, strength
from app.domain.split import cold_positive_rate, is_positive, split_events

BASE = datetime(2026, 1, 1, tzinfo=UTC)
CFG = EvalConfig()


def at(day, hour=0):
    return BASE + timedelta(days=day, hours=hour)


def ev(user, rest, kind, day, rating=None, hour=0):
    return InteractionEvent(user, rest, kind, rating, at(day, hour))


def clicks(user, n, start_rest=1):
    """쌍 n개, 첫 이벤트가 하루 간격으로 늦어진다 (restaurant start_rest 가 가장 이름)."""
    return [ev(user, start_rest + i, "CLICK", i) for i in range(n)]


def known(n=100):
    return set(range(1, n + 1))


def train_rests(res):
    return {e.restaurant_id for e in res.train_events}


def test_ten_pairs_last_two_are_test():
    res = split_events(clicks(1, 10), known(), CFG)
    assert {p.restaurant_id for p in res.test_pairs} == {9, 10}
    assert train_rests(res) == set(range(1, 9))


def test_boundary_five_pairs_one_test_and_four_pairs_all_train():
    res5 = split_events(clicks(1, 5), known(), CFG)
    assert [p.restaurant_id for p in res5.test_pairs] == [5]
    res4 = split_events(clicks(2, 4), known(), CFG)
    assert res4.test_pairs == []
    assert train_rests(res4) == {1, 2, 3, 4}
    assert 2 not in res4.eval_users


def test_ties_broken_by_restaurant_id_and_input_order_independent():
    # 모든 쌍이 같은 시각: 마지막 2개는 restaurant_id 가 가장 큰 2개
    events = [ev(1, r, "CLICK", 0) for r in range(1, 11)]
    shuffled = events[:]
    random.Random(3).shuffle(shuffled)
    a = split_events(events, known(), CFG)
    b = split_events(shuffled, known(), CFG)
    assert {p.restaurant_id for p in a.test_pairs} == {9, 10}
    assert a == b


def test_event_after_cutoff_dropped_from_train_pair_but_pair_stays():
    events = clicks(1, 10)
    # 쌍 1 은 day 0 CLICK, day 20 VISIT. 컷오프 = 쌍 9 의 첫 이벤트 = day 8
    events.append(ev(1, 1, "VISIT", 20))
    res = split_events(events, known(), CFG)
    pair1 = next(p for p in bundle_pairs(res.train_events) if p.restaurant_id == 1)
    assert strength(pair1) == 1
    assert 1 in train_rests(res)


def test_event_exactly_at_cutoff_is_kept():
    events = clicks(1, 10)
    events.append(ev(1, 1, "VISIT", 8))  # 컷오프(day 8)와 같은 시각
    res = split_events(events, known(), CFG)
    pair1 = next(p for p in bundle_pairs(res.train_events) if p.restaurant_id == 1)
    assert strength(pair1) == 4


def test_pair_is_only_on_one_side_and_deterministic():
    events = clicks(1, 10) + clicks(2, 7, start_rest=20)
    a = split_events(events, known(), CFG)
    b = split_events(events, known(), CFG)
    assert a == b
    for user in (1, 2):
        tr = {e.restaurant_id for e in a.train_events if e.user_id == user}
        te = {p.restaurant_id for p in a.test_pairs if p.user_id == user}
        assert tr and te and not tr & te


def test_positive_definition():
    def pair(events):
        return bundle_pairs(events)[0]

    assert not is_positive(pair([ev(1, 1, "CLICK", 0)]))
    assert is_positive(pair([ev(1, 1, "VISIT", 0)]))
    assert not is_positive(pair([ev(1, 1, "REVIEW", 0, rating=2)]))
    assert is_positive(pair([ev(1, 1, "REVIEW", 0, rating=4)]))


def test_positives_in_split_and_eval_users():
    events = clicks(1, 6)  # 테스트 쌍 = 6
    events.append(ev(1, 6, "VISIT", 5, hour=1))
    events += clicks(2, 6, start_rest=20)  # 양성 없음
    res = split_events(events, known(), CFG)
    assert res.positives == {1: [6]}
    assert res.eval_users == [1]
    assert res.test_positive_count == 1


def test_unknown_restaurant_pairs_dropped_and_counted():
    events = clicks(1, 10)  # 음식점 1..10
    res = split_events(events, known_restaurants=set(range(1, 9)), config=CFG)
    assert res.dropped_unknown_restaurant_pairs == 2
    all_rests = train_rests(res) | {p.restaurant_id for p in res.test_pairs}
    assert all_rests <= set(range(1, 9))


def test_cold_positive_rate():
    positives = {1: [5, 6], 2: [7]}
    assert cold_positive_rate(positives, train_restaurants={5}) == 2 / 3
    assert cold_positive_rate({}, set()) == 0.0


def test_user_without_any_training_pair_is_not_evaluated():
    # 학습 구간의 별점이 모두 지워진 유저는 학습 행렬에 없으므로 평가할 수 없다
    events = [
        event
        for rid in range(1, 5)
        for event in (
            ev(1, rid, "REVIEW", rid, 5),
            ev(1, rid, "REVIEW", rid, None, hour=1),
        )
    ]
    events.append(ev(1, 5, "REVIEW", 5, 5))

    res = split_events(events, set(range(1, 6)), EvalConfig(min_user_pairs=5))

    assert res.eval_users == []
    assert res.positives == {}
