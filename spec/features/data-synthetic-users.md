# 합성 유저 페르소나 생성기 (순수 함수)

- 서비스: data (`data/`)
- 관련 일차: 2일차 (시험 태스크: 순환 워크플로 검증 겸용)
- 상태: 승인됨 (구현 완료)

## 목적
추천 평가의 정답지가 될 "심어둔 취향"을 가진 합성 유저를 재현 가능하게 만든다. 이벤트 생성과 DB 적재는 이 스펙의 범위가 아니다.

## 동작
- 함수: `generate_personas(count: int, seed: int, start_id: int = 1_000_000) -> list[Persona]` (`data/sim_users/generator.py`)
- 같은 `(count, seed, start_id)`면 항상 같은 결과를 반환한다. `random.Random(seed)`만 쓰고 전역 난수와 시간에 의존하지 않는다
- `Persona` (frozen dataclass):
  - `user_id: int`: `start_id`부터 1씩 증가 (실유저 ID 공간과 분리하려고 큰 시작값 사용)
  - `category_pref: dict[str, float]`: 키는 `seed_restaurants.generator.CATEGORY_CODES` 전체, 값은 0 이상이고 합이 1
  - `price_tier: int`: 1(저렴) ~ 3(고급)
  - `home`, `work`: `(lng, lat)`, `SEOUL_BOUNDS` 안
  - `distance_sensitivity: float`: 0~1 (클수록 가까운 곳을 선호)
- 취향 생성: 디리클레 분포(`random.gammavariate`로 구현)에 집중도 `alpha`를 두어 유저마다 상위 1~3개 업종이 두드러지게 한다. 전체 업종 평균 분포는 `CATEGORY_WEIGHTS` 비율을 따른다
- 위치 생성: `HOTSPOTS` 혼합 가우시안으로 집을 뽑고, 직장은 집과 다른 핫스팟 쪽으로 뽑는다. 범위를 벗어나면 다시 뽑는다
- 잘못된 입력: `count < 0`이면 `ValueError`, `count == 0`이면 빈 리스트

## 인수 조건 (단위 테스트 위주, DB 불필요)
- [ ] Given 같은 인자 When 두 번 호출 Then 결과가 완전히 같다
- [ ] Given 다른 `seed` When 호출 Then 결과가 다르다
- [ ] Given `count = N, start_id = S` Then 길이는 N이고 `user_id`는 S..S+N-1로 유일하다
- [ ] Given `count = 0` Then 빈 리스트, `count < 0` Then `ValueError`
- [ ] Given 모든 페르소나 Then `category_pref`의 키가 `CATEGORY_CODES`와 정확히 같다
- [ ] Given 모든 페르소나 Then `category_pref` 값은 0 이상이고 합이 1(허용오차 1e-9)이다
- [ ] Given 모든 페르소나 Then `price_tier ∈ {1,2,3}`, `0 ≤ distance_sensitivity ≤ 1`이다
- [ ] Given 모든 페르소나 Then `home`, `work`가 `SEOUL_BOUNDS` 안이다
- [ ] Given `count = 2000` Then 유저 대부분(80% 이상)에서 최대 선호 업종 비중이 0.25 이상이다 (취향이 뚜렷함)
- [ ] Given `count = 2000` Then 유저들의 `category_pref` 평균에서 `KOREAN`이 가장 크다 (`CATEGORY_WEIGHTS` 반영)
- [ ] Given `count = 2000` Then `home`의 종류가 한 핫스팟에만 쏠리지 않는다 (상위 핫스팟 비중 30% 미만)
- [ ] Given 모든 페르소나 Then `home != work`이다
- [ ] Given `generator` 모듈 Then `psycopg`, DB 모듈을 import하지 않는다 (순수 함수)

## 비범위
- 이벤트(방문/리뷰/클릭) 생성, `sim.persona` 적재, `rc` DB 접근, CLI
- 현실적인 인구통계

## 결정 사항 (승인 필요)
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| `data/sim_users/` 새 패키지 | `seed_restaurants`는 음식점 전용 | 기존 패키지에 합치기 |
| `start_id = 1_000_000` | 실유저와 ID 범위 분리 (db-design 결정) | 1부터 시작 |
| 디리클레 취향 + 업종 상수는 `seed_restaurants.generator`에서 import | 업종 코드 단일 출처 | 상수 복제 |
| 단위 테스트만, DB 없음 | 시험 태스크를 빠르게, 순환 검증이 목적 | Testcontainers 포함 |
