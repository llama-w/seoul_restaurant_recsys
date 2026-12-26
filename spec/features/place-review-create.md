# 리뷰 등록 + 리뷰 이벤트 발행

> 2026-12-25: 일기로 바뀜. 현재 기준은 spec/features/place-visit-diary.md

- 서비스: place
- 관련 일차: 6일차 (2/4). 이벤트 계약·Kafka는 [infra-kafka-events.md](infra-kafka-events.md), 소비는 [recommend-worker-review-events.md](recommend-worker-review-events.md)
- 상태: 승인됨 (2026-11-16)
- **전달 수단 변경 (2026-12-09)**: Kafka → Redis Streams ([infra-redis-streams-events.md](infra-redis-streams-events.md)). 이 문서의 Kafka 관련 절(어댑터, 설정, 테스트, 로그 필드)은 그 문서의 "문서 이탈" 표와 인수 조건이 우선한다. 처리 정책·스키마는 그대로
- 승인 질문 번호는 [infra-kafka-events.md](infra-kafka-events.md#승인-질문-6일차-스펙-4개-공통-번호)의 공통 목록

## 목적
로그인한 유저가 음식점에 평점(1~5)과 선택적 본문으로 리뷰를 남긴다. place는 리뷰와 `restaurant_stat`을 한 트랜잭션에 저장하고, 커밋 후 `place.review-created` 이벤트를 발행해 recommend가 유저 취향을 갱신하게 한다.

## 문서와의 충돌 (먼저 읽을 것)
| 항목 | 기존 문서 | 이 스펙 | 처리 |
|---|---|---|---|
| 트랜잭션 경계 | `architecture.md`: 트랜잭션은 application service에서 시작 | place의 application 계층은 프레임워크를 모르는 순수 클래스(`UseCaseConfig`로 조립)라 `@Transactional`을 붙일 수 없다. **리뷰 저장 + 통계 갱신을 하나의 port 메서드**(`ReviewWritePort.create`)로 두고 어댑터가 한 트랜잭션으로 처리한다. 발행은 서비스가 그 뒤에 호출(= 커밋 후) | 규약 문장과 다르다. 대안(`TransactionPort` 추상화)은 메서드 하나 때문에 계층을 늘린다. 승인 시 `architecture.md`에 "place는 원자적 쓰기를 port 메서드 단위로 묶는다" 한 줄 추가 제안 |
| `restaurant_stat` 갱신 방식 | `persistence.md` 현황 표: 리뷰 등록, `restaurant_stat` 갱신 = JPA (예정) | 리뷰 insert는 JPA, `restaurant_stat`은 **SQL 한 문장 upsert**(리뷰 테이블에서 재집계) | 동시 리뷰에서 "행이 없으면 생성, 있으면 갱신"을 JPA로 하면 잠금/재시도가 필요하다. 재집계 upsert는 원자적이고 "재계산 가능한 파생값"(db-design) 정의와 같다. `persistence.md` 표 갱신은 팀장 |
| 비로그인 정책 | gateway-kong: `/api/v1/places` 선택 인증 | 리뷰 등록은 **place가 `X-User-Id` 없으면 401** | 승인 질문 5번. gateway 설정은 바꾸지 않는다 |

## 동작
### 입력
`POST /api/v1/places/{id}/reviews`, 헤더 `X-User-Id`(gateway가 주입), 본문 `{"rating": 5, "content": "맛있어요"}`

| 입력 | 규칙 |
|---|---|
| `id` (경로) | 양의 정수. 아니면 `400 PLACE_INVALID_RESTAURANT_ID` |
| `X-User-Id` | 없으면 `401 PLACE_AUTH_REQUIRED`. 있는데 양의 정수가 아니면 `400 PLACE_INVALID_USER_ID`(4일차와 같은 코드) |
| `rating` | 필수, 정수 1~5. 아니면 `400 PLACE_INVALID_REVIEW` |
| `content` | 선택, 앞뒤 공백 제거 후 0~1000자(유니코드 코드 포인트 기준, 이모지 1개 = 1자). 빈 문자열은 `null`로 저장. 1000자 초과 `400 PLACE_INVALID_REVIEW` |
| 본문 형식 오류(JSON 아님 등) | `400 PLACE_INVALID_REVIEW` |

### 흐름
1. 입력 검증 (`X-User-Id` → 경로 `id` → 본문 순, 첫 오류로 응답)
2. `ReviewWritePort.create(userId, restaurantId, rating, content)` — 한 트랜잭션:
   - 음식점이 없거나 `is_active = false`이면 `RestaurantNotFound` → `404 PLACE_RESTAURANT_NOT_FOUND`
   - `review` insert (JPA). `(user_id, restaurant_id)` 유일 제약 위반이면 `DuplicateReview` → `409 PLACE_REVIEW_DUPLICATE`
   - 재집계 전에 음식점 행을 `SELECT ... FOR NO KEY UPDATE`로 잠근다 (READ COMMITTED에서 동시 리뷰의 재집계 누락 방지. 같은 음식점 리뷰는 직렬화된다, D6-T2 구현 중 추가)
   - `restaurant_stat` upsert: `INSERT ... SELECT count(*), round(avg(rating), 2), now() FROM review WHERE restaurant_id = :id ON CONFLICT (restaurant_id) DO UPDATE SET ...`
   - 저장된 리뷰(`id`, `created_at` 포함) 반환
3. 커밋 후 `ReviewEventPublisher.publish(ReviewCreated(eventId = 새 UUID, occurredAt = created_at, reviewId, userId, restaurantId, rating))`. `requestId`는 도메인 이벤트에 두지 않고 발행 어댑터가 MDC에서 읽어 JSON에 넣는다 (D6-T2 구현 중 정리)
   - **비동기 발행**: 응답을 기다리지 않는다. 실패(브로커 다운, 타임아웃)는 어댑터가 `WARN` 로그(`eventId`, `reviewId`, 사유)로 남기고 삼킨다. 리뷰 등록은 성공(201)으로 응답 (승인 질문 2번)
4. `201` 응답

응답 `201`:
```json
{ "code": 201, "result": { "id": 17, "restaurantId": 913, "userId": 42, "rating": 5, "content": "맛있어요", "createdAt": "2026-11-16T03:12:45Z" } }
```

| 상태 | errorCode | 조건 |
|---|---|---|
| 400 | `PLACE_INVALID_RESTAURANT_ID` | 경로 `id`가 양의 정수 아님 |
| 400 | `PLACE_INVALID_USER_ID` | `X-User-Id` 형식 오류 |
| 400 | `PLACE_INVALID_REVIEW` | 본문 형식, `rating`, `content` 규칙 위반 |
| 401 | `PLACE_AUTH_REQUIRED` | `X-User-Id` 없음 (gateway를 토큰 없이 통과한 요청) |
| 404 | `PLACE_RESTAURANT_NOT_FOUND` | 음식점 없음 또는 폐업 |
| 409 | `PLACE_REVIEW_DUPLICATE` | 이미 이 음식점에 리뷰를 남김 (수정/삭제는 비범위) |

- gateway 경유 시 잘못된/만료 토큰은 gateway가 `401 GATEWAY_INVALID_TOKEN`으로 먼저 끊는다 (기존 동작)

### Flyway `V3__create_review.sql`
db-design의 `review` 그대로: `id bigint identity PK`, `restaurant_id bigint NOT NULL REFERENCES restaurant(id)`, `user_id bigint NOT NULL`, `rating smallint NOT NULL CHECK (rating BETWEEN 1 AND 5)`, `content text NULL`, `created_at timestamptz NOT NULL DEFAULT now()`, `UNIQUE (user_id, restaurant_id)`, 인덱스 `(restaurant_id)`, `(user_id, created_at)`.
- JPA 엔티티가 처음 생기므로 `spring.jpa.hibernate.ddl-auto=validate`를 설정한다 (`persistence.md`의 예고대로)

### Kafka 발행 어댑터 (`ReviewKafkaPublisher`)
- `spring-kafka` `KafkaTemplate<String, String>`: 키 `userId`, 값은 Jackson으로 직렬화한 이벤트 JSON
- 프로듀서: `acks=all`, `enable.idempotence=true`, `delivery.timeout.ms=10000`, `request.timeout.ms=5000`(`delivery.timeout.ms ≥ linger.ms + request.timeout.ms` 제약), `max.block.ms=2000`(브로커 다운 시 요청 스레드가 오래 막히지 않게)
- 토픽 생성: `NewTopic("place.review-created", 3, 1)` 빈
- 설정: `spring.kafka.bootstrap-servers=${PLACE_KAFKA_BOOTSTRAP:localhost:9094}`
- `requestId`는 `RequestIdFilter`가 MDC에 넣은 값

## 인수 조건
### domain (순수 단위)
- [ ] Given `rating` 0, 6, `null` When 리뷰 입력을 만들면 Then 검증 오류. 1과 5는 통과
- [ ] Given `content` `"  맛있어요  "` Then `"맛있어요"`, `"   "`와 `""` Then `null`, 1001자 Then 검증 오류, 1000자 통과

### application (port fake)
- [ ] Given 정상 입력 When 등록하면 Then `ReviewWritePort.create`가 1회, 그 **뒤에** `ReviewEventPublisher.publish`가 1회 호출되고 이벤트의 `reviewId`/`userId`/`restaurantId`/`rating`/`occurredAt`이 저장 결과와 같다
- [ ] Given 두 번 등록 Then 두 이벤트의 `eventId`가 다르다 (UUID)
- [ ] Given `create`가 `RestaurantNotFound` 또는 `DuplicateReview`를 던짐 Then 같은 예외가 전파되고 `publish`가 호출되지 않는다
- [ ] Given `publish`가 예외를 던지는 fake Then 서비스는 예외 없이 저장 결과를 반환한다 (발행 실패가 등록을 실패시키지 않음. 실제 어댑터는 예외를 삼키지만 서비스도 방어)

### adapter in (MockMvc, 유스케이스 fake)
- [ ] Given 정상 요청 Then `201`, `code == 201`, 본문 필드가 위 예시와 같은 이름
- [ ] Given `X-User-Id` 없음 Then `401 PLACE_AUTH_REQUIRED`. `abc`/`0` Then `400 PLACE_INVALID_USER_ID`
- [ ] Given 경로 `id` `abc`/`0` Then `400 PLACE_INVALID_RESTAURANT_ID`
- [ ] Given 본문 없음, JSON 아님, `rating` 누락/`"5"`(문자열)/0/6, `content` 1001자 Then `400 PLACE_INVALID_REVIEW`
- [ ] Given 유스케이스가 `RestaurantNotFound` / `DuplicateReview` Then `404 PLACE_RESTAURANT_NOT_FOUND` / `409 PLACE_REVIEW_DUPLICATE`
- [ ] Given `GET /api/v1/places/1/reviews` Then `405 PLACE_METHOD_NOT_ALLOWED` (조회는 비범위)
- [ ] Given 기존 `GET /api/v1/places/recommend`, `GET /api/v1/places` Then 경로 추가 후에도 그대로 동작한다 (경로 충돌 없음)

### adapter out — 영속성 (Testcontainers PostGIS)
- [ ] Given 활성 음식점 When `create` Then `review` 1행, `restaurant_stat`이 `(1, rating)`으로 생긴다
- [ ] Given 같은 음식점에 다른 유저가 평점 5, 4, 2 Then `restaurant_stat`이 `(3, 3.67)`
- [ ] Given 같은 유저가 같은 음식점에 두 번 Then 두 번째는 `DuplicateReview`이고 `review`/`restaurant_stat`이 첫 번째 상태 그대로 (롤백)
- [ ] Given 폐업 음식점, 없는 음식점 Then `RestaurantNotFound`이고 아무 행도 생기지 않는다
- [ ] Given 같은 음식점에 서로 다른 유저 10명이 동시에 등록 Then `review_count = 10` (재집계 upsert의 원자성)
- [ ] Given 앱 기동 Then `ddl-auto=validate`가 통과한다 (엔티티와 V3가 일치)
- [ ] Given 리뷰 등록 후 `GET /api/v1/places?bbox=...` Then 그 음식점의 `reviewCount`/`ratingAvg`가 반영되고 인기순 위치가 바뀐다

### adapter out — 발행 (Testcontainers Kafka 또는 `EmbeddedKafka`)
- [ ] Given 이벤트 When 발행하면 Then `place.review-created`에서 읽은 레코드의 키가 `userId` 문자열이고, 값이 `contracts/events/place.review-created.json` 스키마를 통과한다 (스키마 파일을 `../contracts`에서 읽어 검증. 검증 라이브러리는 테스트 의존성으로만 추가, 아래 "확신 약함")
- [ ] Given 값 JSON Then `content`가 없고 `requestId`가 MDC 값이다
- [ ] Given 브로커에 연결할 수 없는 설정 When 발행하면 Then 약 2초 안에 반환되고 예외가 밖으로 나오지 않으며 `WARN` 로그에 `eventId`가 있다

### 종단
- [infra-kafka-events.md](infra-kafka-events.md)의 종단 스크립트 6·7단계(409, 401)

## 구현 범위 (헥사고날)
| 계층 | 구성 |
|---|---|
| domain | `NewReview`(rating/content 검증·정규화), `Review`, `ReviewCreated`(이벤트 값 객체) |
| application | port in `CreateReviewUseCase`, port out `ReviewWritePort`, `ReviewEventPublisher`, 서비스 `CreateReviewService`, 예외 `RestaurantNotFoundException`, `DuplicateReviewException` |
| adapter in | `ReviewController`(`POST /api/v1/places/{id}/reviews`), 요청/응답 DTO, `ApiExceptionHandler`에 새 오류 매핑 |
| adapter out | `persistence/ReviewEntity`, `ReviewJpaRepository`, `ReviewPersistenceAdapter`(`@Transactional`, 활성 확인 + insert + stat upsert), `messaging/ReviewKafkaPublisher` |
| config | `UseCaseConfig` 빈, Kafka 토픽 빈, `application.yaml`(Kafka, `ddl-auto=validate`) |
| 마이그레이션 | `V3__create_review.sql` |
| 의존성 | `spring-boot-starter-kafka`(또는 `spring-kafka`), 테스트 `testcontainers-kafka`(또는 `spring-kafka-test`), JSON Schema 검증 라이브러리(테스트 전용) |

테스트 순서: domain → 서비스(fake) → 컨트롤러 슬라이스 → 영속성 통합 → 발행 통합.

## 비범위
- 리뷰 조회/수정/삭제, 사진, 신고, 페이지네이션
- 아웃박스, 발행 재시도 (승인 질문 2번)
- 리뷰 시 타일 캐시 무효화 → [place-tile-cache.md](place-tile-cache.md)가 이 서비스에 무효화 호출을 추가한다 (타일 태스크가 7일차로 밀리면 그때)
- 합성 리뷰로 `restaurant_stat` 백필 (4일차 승인 1번: 그대로 둔다)
- gateway 라우트 분리(인증 필수 라우트)

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 401을 place가 낸다 | gateway 설정 변경 없이 봉투 형식이 유지된다. 내부 서비스도 `X-User-Id` 없이는 쓰기를 거부하는 방어선이 된다 | Kong에 `POST /api/v1/places/{id}/reviews` 인증 필수 라우트 추가(정규식 경로 + 메서드 매칭, Kong 기본 401 `{"message":"Unauthorized"}`는 봉투가 아니라 `post-function` 수정 필요) |
| 리뷰 + 통계 한 트랜잭션, 발행은 커밋 후 비동기 | 등록 응답이 Kafka 상태에 묶이지 않는다. 커밋 전에 발행해 롤백된 리뷰의 이벤트가 나가는 일이 없다 | 트랜잭셔널 아웃박스(테이블 + 폴러, 반나절 이상), 동기 발행(브로커 장애가 리뷰 등록 장애가 됨), 트랜잭션 안 발행(유령 이벤트) |
| `restaurant_stat`은 리뷰 재집계 upsert | 동시성에 안전하고 언제 실행해도 같은 값(파생값) | 증분 `review_count + 1`(어긋나면 복구 불가), JPA 조회 후 갱신(경합) |
| 중복 리뷰는 409, 수정은 비범위 | db-design 유일 제약과 일치. 수정은 이벤트 의미(평점 변경)가 달라져 범위가 커진다 | upsert로 덮어쓰기(이벤트 중복·의미 모호) |
| 폐업 음식점 리뷰 404 | 지도에 나오지 않는 음식점이다 | 허용 |
| `content` 1000자 상한 | 최소한의 남용 방지. 근거 있는 값은 아님 | 무제한, 500자 |
| `ReviewCreated.occurredAt` = `created_at` | 학습 분할(시간순)과 같은 의미의 시각 | 발행 시각 |

## 확신이 약한 부분
- Spring Boot 4.1에서 Kafka 스타터 아티팩트 이름(`spring-boot-starter-kafka` 신설 여부)은 확인하지 않았다. 없으면 `org.springframework.kafka:spring-kafka`
- JVM용 JSON Schema 2020-12 검증 라이브러리(예: `com.networknt:json-schema-validator`)의 Jackson 3(`tools.jackson`) 호환 여부를 모른다. 안 맞으면 발행 계약 검사는 "필수 필드·타입 단언"으로 낮추고 정식 스키마 검증은 rc 쪽 테스트에 맡긴다
- `max.block.ms=2000`이면 브로커 다운 시 첫 리뷰 요청이 최대 2초 늦어진다. 비동기 발행이라도 메타데이터 조회는 호출 스레드에서 막힐 수 있다
