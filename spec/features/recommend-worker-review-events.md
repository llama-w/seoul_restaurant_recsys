# recommend-worker: 리뷰 이벤트 소비 → 유저 벡터 갱신 (fold-in)

> 2026-12-25: 일기로 바뀜. 현재 기준은 spec/features/place-visit-diary.md

- 서비스: recommend (`seoul_restaurant_recsys_rc`), 실행 단위 worker
- 관련 일차: 6일차 (3/4). 계약·compose는 [infra-kafka-events.md](infra-kafka-events.md), 발행은 [place-review-create.md](place-review-create.md)
- 상태: 승인됨 (2026-11-16)
- **전달 수단 변경 (2026-12-09)**: Kafka → Redis Streams ([infra-redis-streams-events.md](infra-redis-streams-events.md)). 이 문서의 Kafka 관련 절(어댑터, 설정, 테스트, 로그 필드)은 그 문서의 "문서 이탈" 표와 인수 조건이 우선한다. 처리 정책·스키마는 그대로
- 선행: [recommend-als-training.md](recommend-als-training.md) (가중치/신뢰도 규칙, Redis 키 계약), [recommend-rank-api.md](recommend-rank-api.md) (rank가 읽는 유저 벡터)
- 승인 질문 번호는 [infra-kafka-events.md](infra-kafka-events.md#승인-질문-6일차-스펙-4개-공통-번호)의 공통 목록

## 목적
`place.review-created` 이벤트를 소비해 `rc.interaction`에 저장하고, 그 유저의 벡터를 **아이템 벡터는 고정한 채** 다시 계산(fold-in)해 서빙 중인 모델의 Redis hash에 쓴다. 다음 rank 호출부터 바뀐 취향이 반영되고, 신규 유저는 첫 리뷰로 `popularity`에서 `als`로 바뀐다.

## 문서와의 충돌 (먼저 읽을 것)
| 항목 | 기존 문서 | 이 스펙 | 처리 |
|---|---|---|---|
| `interaction` 컬럼 | db-design: `id, user_id, restaurant_id, event_type, rating, occurred_at` | `event_id uuid NULL` + 유일 인덱스 추가 (Alembic `0002`) | 소비 멱등성 키 (승인 질문 4번). 합성 행은 `NULL`(PostgreSQL 유일 인덱스는 NULL끼리 충돌하지 않음). db-design 갱신은 팀장 |
| 학습 스펙 "모델에 없는 유저 처리는 4일차 API 몫" / 배치만 Redis에 씀 | 학습 배치가 버전 hash의 유일한 작성자 | worker가 **현재 버전의 users hash에 유저 1명씩 덮어쓴다** | 키 계약(형식·키 이름)은 그대로. 작성자가 둘이 되는 점과 학습 전환 중 경합은 아래 "학습 배치와의 관계" |

## 동작
### 실행
- `python -m app.adapter.inbound.messaging` (compose `recommend-worker`, 같은 이미지)
- 설정: `RC_KAFKA_BOOTSTRAP`(기본 `localhost:9094`), `RC_DB_URL`/`POSTGRES_*`, `REDIS_URL` (기존 해석 함수 재사용)
- `aiokafka` 컨슈머: 그룹 `recommend-worker`, 토픽 `place.review-created`, `enable_auto_commit=False`, `auto_offset_reset=earliest`
- 메시지는 한 번에 하나씩 처리하고, 처리가 끝난 뒤 그 오프셋을 커밋한다 (**최소 한 번**). DB/Redis 호출은 동기(psycopg, redis-py)라 `asyncio.to_thread`로 감싸 이벤트 루프(하트비트)를 막지 않는다
- SIGTERM이면 현재 메시지를 마치고 커밋 후 종료

### 메시지 처리
1. **파싱**: JSON → `ReviewCreated`(pydantic, 계약 스키마와 같은 필드·범위, 모르는 필드 무시). 실패하면 `ERROR` 로그(파티션, 오프셋, 원문 앞 200자)를 남기고 **커밋하고 건너뛴다** (독약 메시지가 파티션을 막지 않게)
2. **저장**: `interaction`에 `(user_id, restaurant_id, 'REVIEW', rating, occurred_at, event_id)` insert, `ON CONFLICT (event_id) DO NOTHING`. 중복(이미 처리된 이벤트)이어도 다음 단계를 계속한다 (저장 후 Redis 쓰기 전에 죽었던 경우를 복구하기 위해. fold-in은 결과가 같아 반복해도 안전)
3. **모델 확인**: `GET rc:model:current` → 없으면 끝 (학습 전. 다음 학습이 이 행을 포함한다)
4. **아이템 모델 로드** (run별 메모리 캐시, 아래)
5. **유저 이력**: 이 유저의 `interaction` 전체를 읽어 학습과 **같은** `bundle_pairs` → `strength` → `confidence(alpha)`로 쌍별 신뢰도를 만든다. 모델에 벡터가 없는 음식점은 뺀다
6. 남은 쌍이 0개면 끝 (벡터를 만들지 않는다. 계속 `popularity`)
7. **fold-in**: `x = solve(YᵀY + λI + Σᵢ (cᵢ − 1) yᵢyᵢᵀ, Σᵢ cᵢ yᵢ)` (선호 `p=1`, implicit ALS의 유저 갱신식과 같음)
8. **쓰기**: `HSET rc:model:{run}:users {user_id} <float32 LE bytes>`
9. **전환 확인**: `current`를 다시 읽어 3의 run과 다르면(그 사이 학습이 전환됨) 4부터 한 번 더 (최대 2회)
10. 오프셋 커밋, `INFO` 로그(`eventId`, `requestId`, `userId`, run, 쌍 수, 신규 insert 여부, 처리 ms)

### 아이템 모델 캐시
- run별로 한 번 로드해 메모리에 둔다: `HGETALL rc:model:{run}:items` → `restaurant_id → 행` 인덱스와 `Y`(float32, n×f), `YᵀY`(f×f, 미리 계산), `λ = model_run.params.regularization`, `alpha = model_run.params.alpha`, `factors`
- `current`가 바뀌면 새 run으로 다시 로드하고 이전 run 캐시는 버린다 (1.2만 × 64 × 4B ≈ 3MB)
- `model_run`에 그 run 행이 없거나 `params`에 값이 없으면 `ERROR` 로그 후 이 메시지는 3의 "모델 없음"과 같이 처리 (저장만 하고 끝)

### 실패 처리
| 상황 | 처리 |
|---|---|
| 파싱/스키마 오류 | 로그, 커밋, 건너뜀 |
| DB·Redis 연결 오류, 타임아웃 | 커밋하지 않고 같은 메시지를 지수 백오프(1, 2, 4 … 최대 30초)로 **무한 재시도**. 인프라가 돌아오면 이어서 처리 |
| 그 외 예상하지 못한 예외(코드 결함, 수치 오류) | 같은 메시지를 3회 재시도 후 `ERROR` 로그(스택 포함), 커밋, 건너뜀. DLQ는 비범위 |
| 인프라 재시도 중 SIGTERM | 커밋 없이 종료. 다음 기동에서 같은 메시지부터 처리 (D6-T3 추가) |
| Redis 응답 없음 | worker Redis 클라이언트 `socket_timeout=5`초로 끊고 연결 오류와 같이 재시도 (D6-T3 추가) |
| 연립방정식 풀이 실패(특이 행렬) | λ>0이면 양의 정부호라 일어나지 않아야 한다. 일어나면 위 "예상하지 못한 예외" |

### 학습 배치와의 관계
- 학습 배치는 `interaction` 전체(실제 리뷰 포함)로 새 버전을 쓰고 `current`를 바꾼다. 그 뒤 worker는 새 run의 아이템으로 캐시를 다시 만든다
- **경합 창**: 학습이 `interaction`을 읽은 뒤 ~ `current` 전환 사이에 들어온 이벤트는 옛 run에만 fold-in되고 새 run의 벡터에는 빠진다 (9단계는 처리 도중 전환만 잡는다). 해당 유저의 다음 이벤트나 다음 학습에서 복구된다. 1주일 MVP에서는 이 한계를 문서화만 한다 (비범위)
- 학습 배치는 worker가 옛 run에 쓴 벡터를 덮어쓰지 않는다 (새 run은 새 hash). 옛 run hash는 기존 정리 규칙(직전 1개 보존)대로 지워진다

### Alembic `0002_add_interaction_event_id`
- `ALTER TABLE interaction ADD COLUMN IF NOT EXISTS event_id uuid`, `CREATE UNIQUE INDEX IF NOT EXISTS uq_interaction_event_id ON interaction (event_id)`. `0001`과 같이 `migrations/sql/0002_*.sql` 파일을 실행
- data `sim_users` 적재는 `COPY ... (user_id, restaurant_id, event_type, rating, occurred_at)`로 컬럼을 명시하므로 영향 없음. data 통합 테스트 픽스처는 `0002` SQL도 적용하도록 바꾼다

## 인수 조건
### domain (순수 단위, numpy만)
- [ ] Given 작은 `Y`(5×3), 신뢰도 2개, λ When `fold_in` Then 결과가 `numpy.linalg.solve`로 직접 푼 정규방정식 해와 같다 (허용 오차 1e-5)
- [ ] Given 같은 `Y`, `YᵀY`, 쌍, λ When `fold_in`과 `implicit`의 `AlternatingLeastSquares.recalculate_user`(같은 `item_factors`, `regularization`, `alpha=1.0`)를 비교하면 Then 같다 (허용 오차 1e-4. implicit 비교 테스트는 adapter 테스트 폴더에 둔다: domain은 implicit을 import하지 않음)
- [ ] Given 학습 데이터로 학습한 모델의 유저 u When u의 쌍으로 fold-in하면 Then 학습된 u 벡터와 코사인 유사도가 0.95 이상이다 (학습이 수렴했다면 fold-in ≈ 마지막 유저 갱신. 확신 약함, 아래)
- [ ] Given 유저 이벤트 `[REVIEW 5]` 하나 Then 쌍 1개, `r = 9`, `c = 1 + alpha·9` (학습의 `strength`/`confidence` 재사용 확인)
- [ ] Given 유저 이벤트 중 모델에 없는 음식점만 있음 Then 쌍 0개로 "벡터 없음"
- [ ] Given `ReviewCreated` 파서 When 계약 예시 JSON Then 성공하고, `rating: 6`, `userId: 0`, `eventId` 누락, JSON 아님 각각 파싱 오류. 모르는 필드(`"extra": 1`)는 무시
- [ ] Given `domain` 모듈 Then `implicit`, `redis`, `psycopg`, `aiokafka`를 import하지 않는다

### application (port fake)
- [ ] Given `current` 없음 When 처리하면 Then insert 1회, 유저 이력 조회·벡터 쓰기 0회
- [ ] Given `current=7`, 유저 이력에 모델 음식점 2개 Then 벡터 쓰기 1회 (`run=7`, 길이 `factors`)
- [ ] Given insert가 "중복"을 반환 Then 그래도 fold-in과 벡터 쓰기를 한다
- [ ] Given 처리 도중 `current`가 7 → 8로 바뀌는 fake Then 8 기준으로 다시 계산해 run 8에도 쓴다 (최대 2회)
- [ ] Given 같은 run으로 두 이벤트 처리 Then 아이템 모델 로드는 1회 (캐시), run이 바뀌면 다시 로드
- [ ] Given `model_run` 행 없음 fake Then insert만 하고 벡터 쓰기 없음, 예외 없음

### adapter in — 컨슈머 루프 (Kafka 없이, 메시지 소스 fake)
- [ ] Given 정상 메시지 3개 Then 서비스 3회 호출, 각 처리 뒤 오프셋 커밋 (순서: 처리 → 커밋)
- [ ] Given 파싱 불가 메시지 Then 서비스 호출 없이 커밋되고 다음 메시지로 넘어간다
- [ ] Given 서비스가 연결 오류를 2번 던진 뒤 성공 Then 같은 메시지로 3회 호출되고 그 사이 커밋이 없다 (백오프 대기는 fake 시계로)
- [ ] Given 서비스가 예상하지 못한 예외를 계속 던짐 Then 3회 시도 후 커밋하고 다음 메시지로 넘어간다

### 통합 (Testcontainers)
- [ ] (Postgres) Given `alembic upgrade head` Then `interaction.event_id`와 유일 인덱스가 있고, 같은 `event_id` 두 번 insert하면 두 번째는 "중복"이고 행은 1개. `event_id NULL` 행은 여러 개 가능
- [ ] (Postgres) Given 기존 합성 행이 있는 DB When `0002` 적용 Then 행이 그대로이고 `event_id`는 `NULL`
- [ ] (Redis + Postgres) Given 학습 배치 어댑터로 run 3을 쓰고 `current=3` When 신규 유저의 리뷰 이벤트를 처리하면 Then `rc:model:3:users`에 그 유저 벡터가 생기고, rank 서비스(실제 Redis 읽기 어댑터)가 그 유저에 대해 `strategy=als`를 반환한다
- [ ] (Kafka + Postgres + Redis) Given 토픽에 계약 예시 형태 메시지 2개(같은 `eventId` 포함 중복 1개) When worker를 띄우면 Then `interaction`에 1행, 컨슈머 그룹 오프셋이 끝까지 커밋된다
- [ ] (data) Given data 통합 테스트 픽스처가 `0001`, `0002` SQL을 적용 Then 기존 sim_users 적재 테스트가 통과한다

### 종단
- [infra-kafka-events.md](infra-kafka-events.md) 종단 스크립트 4·5·8·9단계

## 구현 범위 (헥사고날)
| 계층 | 구성 |
|---|---|
| domain | `fold_in(Y, YtY, rows, confidences, reg)`, `ReviewCreated` 값 객체(검증은 adapter의 pydantic, domain은 dataclass), 기존 `signals` 재사용 |
| application | port in `ApplyReviewEventUseCase`, port out `InteractionWriter`(insert, 중복 여부 반환), `UserHistoryReader`(유저의 이벤트), `ItemModelLoader`(run → 아이템 행렬·인덱스), `ModelParamsReader`(run → λ, alpha), `UserVectorWriter`, 기존 `VectorReader.current_run_id`. 서비스 `ApplyReviewEventService`(아이템 모델 캐시 보유) |
| adapter in | `messaging/__main__.py`(조립), `messaging/consumer.py`(aiokafka 루프, 파싱, 재시도·커밋 정책), pydantic 메시지 모델 |
| adapter out | `persistence/`(interaction insert/조회, model_run params 조회: psycopg SQL), `cache/redis_store.py`에 `HGETALL items`, `HSET users` 추가 |
| 마이그레이션 | `0002_add_interaction_event_id` + SQL 파일 |
| 의존성 | `aiokafka`(이미 있음), `pydantic`(FastAPI로 이미 있음), dev testcontainers(`apache/kafka:3.9.0`을 `DockerContainer`로 띄움. Python `KafkaContainer`는 Confluent 이미지 전용이라 쓰지 않음, D6-T3), `jsonschema`(계약 검사) |

## 비범위
- 클릭/방문 이벤트 (승인 질문 3번), 리뷰 수정/삭제 이벤트
- 아이템 벡터 갱신, 신규 음식점 벡터(다음 학습까지 벡터 없음 → rank에서 맨 아래)
- DLQ 토픽, 정확히 한 번 처리, 배치 소비 최적화, worker 다중 인스턴스 검증
- 학습 전환 경합 창 해소 (위 "학습 배치와의 관계")
- 증분 학습 자동 트리거 (학습은 지금처럼 수동 실행)
- worker 헬스체크/지표 엔드포인트 (7일차 관측에서 판단)

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| fold-in(아이템 고정, 유저만 재계산) | 학습과 같은 목적함수의 유저 갱신 한 단계라 벡터 공간이 일관되고, 유저 1명당 f×f 연립방정식 하나(밀리초) | 전체 재학습(분 단위, 이벤트마다 불가), 유저 벡터에 리뷰 아이템 벡터를 더하는 휴리스틱(스케일·근거 없음) |
| fold-in을 numpy로 직접 구현, implicit은 비교 테스트에만 | domain 순수 함수로 테스트 가능. `implicit` 모델 객체를 worker에서 재구성할 필요가 없다. 식은 implicit `user_linear_equation`과 같음 | `implicit.recalculate_user`를 worker에서 호출(모델 객체에 `item_factors`·`YtY`를 끼워 넣는 비공개 사용) |
| 유저 이력 전체로 재계산 | 이벤트 하나만 더하는 증분식은 쌍 묶기 규칙(같은 쌍 중복, 낮은 평점이 방문 가중치를 지움)을 다시 구현해야 한다. 유저 이력은 수십 행이라 조회가 싸다 | 이벤트 하나로 증분 갱신 |
| `event_id` 유일 인덱스로 멱등 | 최소 한 번 소비에서 중복 저장을 DB가 막는다. 처리 기록 테이블이 따로 필요 없다 | 처리된 `eventId`를 Redis set에 기록(DB와 원자적이지 않음), `(user, restaurant, REVIEW)` 유일(합성 데이터 규칙과 엮여 위험) |
| 중복이어도 fold-in 반복 | 저장 후 Redis 쓰기 전 장애를 복구. 결과가 같아 무해 | 중복이면 건너뜀(벡터 누락 가능) |
| 처리 후 커밋, 연결 오류는 무한 재시도 | 인프라 장애 동안 이벤트를 잃지 않는다. 파티션이 막히는 것은 인프라가 죽은 동안이라 허용 | 자동 커밋(처리 전 커밋으로 유실), 연결 오류도 n회 후 건너뜀(유실) |
| 독약/결함 메시지는 로그 후 건너뜀 | DLQ 없이 파티션 정지를 피한다. 7일차 로그 대시보드에서 `ERROR`로 보인다 | DLQ 토픽(범위 증가), 무한 재시도(파티션 영구 정지) |
| 아이템 모델을 run별 메모리 캐시 | 이벤트마다 1.2만 건 `HGETALL`과 `YᵀY` 계산을 피한다. run이 바뀌면 다시 읽으므로 일관성 유지 | 이벤트마다 필요한 아이템만 `HMGET`(이력 음식점 수십 건은 싸지만 `YᵀY`는 전체 Y가 필요) |
| 동기 어댑터 + `asyncio.to_thread` | 기존 psycopg/redis-py 동기 어댑터를 그대로 재사용 | async 드라이버로 새 어댑터(중복 구현) |

## 확신이 약한 부분
- "학습된 유저 벡터 ≈ fold-in 결과(코사인 ≥ 0.95)": ALS는 마지막 반복에서 유저를 먼저/나중에 갱신하는 순서와 반복 수(15)에 따라 차이가 날 수 있다. 실패하면 임계값을 측정해서 스펙을 고치고, 정확성 검증은 정규방정식·implicit 비교 테스트 두 개에 맡긴다
- `model_run.params`에 `regularization`과 `alpha`가 3일차 형식(`params.regularization`, `params.alpha`) 그대로 있다고 가정했다
- 리뷰 1~3건만 있는 신규 유저의 fold-in 벡터가 의미 있는 순서를 만드는지(리뷰한 음식점과 비슷한 업종이 위로 오는지)는 측정 전이다. 종단 기준은 "`als`로 전환되고 순서가 달라짐"까지만 요구한다
