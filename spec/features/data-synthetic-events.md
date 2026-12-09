# 합성 이벤트(클릭/방문/리뷰) 생성기 (순수 함수)

- 서비스: data (`data/`)
- 관련 일차: 2일차 (합성 페르소나 다음 단계)
- 상태: 승인됨 (구현 완료)
- 선행: [data-synthetic-users.md](data-synthetic-users.md) (`Persona`), [data-synthetic-restaurants.md](data-synthetic-restaurants.md)

## 목적
페르소나의 심어둔 취향이 반영된 상호작용 로그를 재현 가능하게 만든다. 3일차 ALS 학습의 입력이자, "복원한 취향과 심어둔 취향의 일치도" 평가의 근거가 된다. DB 적재는 이 스펙의 범위가 아니다.

## 동작
- 함수: `generate_interactions(personas, restaurants, seed, *, mean_events=30, end=<datetime>, days=180) -> list[Interaction]` (`data/sim_users/events.py`)
- 입력 `restaurants`는 `RestaurantRef(restaurant_id: int, category_code: str, lng: float, lat: float)` 목록 (DB의 `place.restaurant`에서 읽은 값을 적재 단계가 변환한다. 이 함수는 DB를 모른다). 비활성 음식점은 호출 전에 걸러서 넘긴다
- `Interaction` (frozen dataclass): `user_id, restaurant_id, event_type ('CLICK'|'VISIT'|'REVIEW'), rating: int | None (REVIEW일 때만 1~5), occurred_at: datetime (tz-aware UTC)`. [db-design](../plan/db-design.md)의 `rc.interaction`과 같은 필드
- 결정성: `random.Random(seed)`만 사용. 현재 시각에 의존하지 않고 `end`를 인자로 받는다 (`occurred_at`은 `[end - days, end]` 범위)
- 유저별 접촉 수: 평균 `mean_events`인 분포(포아송 근사, 최소 1)로 **접촉한 음식점 수**를 정한다
- 음식점 선택 확률 ∝ `category_pref[category]` × 거리 감쇠. 거리는 해당 음식점에서 `home`과 `work` 중 가까운 쪽까지의 거리(km). `distance_sensitivity`가 클수록 감쇠가 가파르다 (감쇠식은 구현에서 상수로 고정하고 문서화)
- 한 음식점에 대한 이벤트는 깔때기 구조다: 접촉하면 `CLICK` 1건, 확률 `p_visit`으로 `VISIT`, 방문한 경우 확률 `p_review`로 `REVIEW`. 각 이벤트의 `occurred_at`은 CLICK ≤ VISIT ≤ REVIEW 순이다
- `p_visit`은 해당 업종 선호도가 높을수록 커진다. `rating`은 선호도가 높을수록 높은 값이 나오도록 (노이즈 포함) 정한다
- 같은 `(user_id, restaurant_id)`에서 `CLICK`, `VISIT`, `REVIEW`는 각각 최대 1건 (review 유일 제약과 일치)
- 반환은 `occurred_at` 오름차순 (같으면 `user_id`, `restaurant_id`, 이벤트 순서로 안정 정렬)
- 가격대(`price_tier`)는 음식점에 가격 정보가 없어서([db-design](../plan/db-design.md) "의도적으로 뺀 것") 이 단계에서 쓰지 않는다
- 입력 오류: `mean_events < 1`, `days < 1`이면 `ValueError`. 페르소나나 음식점이 비면 빈 리스트. 유저가 접촉 가능한 음식점보다 많이 접촉하려 하면 가능한 만큼만 (중복 없이)

## 인수 조건 (단위 테스트 위주, DB 불필요)
- [ ] Given 같은 인자 When 두 번 호출 Then 결과가 완전히 같다
- [ ] Given 다른 `seed` Then 결과가 다르다
- [ ] Given 빈 페르소나 또는 빈 음식점 Then 빈 리스트
- [ ] Given `mean_events < 1` 또는 `days < 1` Then `ValueError`
- [ ] Given 모든 이벤트 Then `user_id`는 입력 페르소나의 것이고 `restaurant_id`는 입력 음식점의 것이다
- [ ] Given 모든 이벤트 Then `rating`은 `REVIEW`일 때만 1~5 정수이고 그 외에는 `None`이다
- [ ] Given 모든 이벤트 Then `occurred_at`은 tz-aware이고 `[end - days, end]` 안이다
- [ ] Given 한 `(user, restaurant)` Then `VISIT`은 `CLICK` 뒤, `REVIEW`는 `VISIT` 뒤 시각이고 `VISIT`/`REVIEW`는 선행 이벤트 없이 존재하지 않는다
- [ ] Given 한 `(user, restaurant)` Then 이벤트 종류별로 최대 1건이다
- [ ] Given 결과 Then `occurred_at` 오름차순이다
- [ ] Given 유저 2000명 규모 Then 유저당 접촉 음식점 수의 평균이 `mean_events`의 ±20% 안이다
- [ ] Given 유저 2000명 규모 Then 이벤트 수가 `CLICK ≥ VISIT ≥ REVIEW`이고 세 종류 모두 1건 이상이다
- [ ] Given 한 업종을 강하게 선호하는 페르소나 Then 그 유저의 접촉 중 해당 업종 비중이 전체 음식점의 해당 업종 비중보다 크다 (취향 반영)
- [ ] Given 거리 민감도가 높은 페르소나와 낮은 페르소나 Then 접촉한 음식점의 집/직장까지 평균 거리가 높은 쪽이 더 짧다
- [ ] Given 취향이 높은 업종의 방문 Then 평균 `rating`이 낮은 업종보다 높다 (통계)
- [ ] Given `events` 모듈 Then DB 모듈(`psycopg`)을 import하지 않는다 (순수 함수)

## 비범위
- `rc.interaction` 적재, CLI, 시간대별/요일별 패턴, 재방문(같은 음식점 반복 방문), `restaurant_stat` 재집계
- 가격대 반영

## 결정 사항 (승인 필요)
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 음식점을 `RestaurantRef`로 받음 | DB 없이 단위 테스트 가능, 적재 단계가 변환 | 함수 안에서 DB 조회 |
| 전 음식점 점수 계산 대신 후보 샘플링 | 1만 유저 × 5만 음식점 전수 계산은 너무 느림. 구현은 업종×격자 인덱스 등으로 후보를 줄이되, 결과 분포는 위 규칙을 따른다 | 전수 가중 추첨 |
| 재방문 없음 (쌍당 이벤트 종류별 1건) | review 유일 제약과 일치, ALS 입력이 단순해짐 | 같은 음식점 반복 이벤트 |
| `end`를 인자로 받음 | 시각 의존 제거로 재현성 확보 (시간순 80/20 분할 평가에도 필요) | `datetime.now()` |
