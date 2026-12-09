# 이벤트 전달 전환: Kafka → Redis Streams

- 서비스: infra, contracts (place 발행 / recommend-worker 소비)
- 상태: **승인됨 (2026-12-09)** — 승인 질문 1~9 모두 추천안대로
- 작성: 2026-12-09 (기획자)
- 대체: [infra-kafka-events.md](infra-kafka-events.md)의 "Kafka 도입" 결정·토픽·compose 부분 (승인 시 그 문서에 "대체됨" 표시. 이벤트 스키마·종단 확인 절은 그대로 유효)
- 선행 (필수): [infra-runtime-hardening.md](infra-runtime-hardening.md) (승인됨, `feature/infra-runtime-hardening`에 구현 커밋 `26696e9`, **develop 미병합**). Redis 볼륨 + AOF everysec가 이 전환의 전제다 (아래 "Redis 영속·메모리와의 관계")
- 관련: [place-review-create.md](place-review-create.md) (발행), [recommend-worker-review-events.md](recommend-worker-review-events.md) (소비), `feature/infra-runtime-hardening`의 `spec/features/infra-deploy-vm.md` (Lightsail 2GB 메모리 예산)

## 외부에 보이는 변경 목록
- 공개 API(`/api/v1/*`) 요청·응답·상태코드·에러코드: **없음**. 리뷰 등록은 지금처럼 `201`, 발행 실패를 응답에 드러내지 않는다
- 이벤트 계약 `contracts/events/place.review-created.json`: **스키마(필드·타입·필수) 변경 없음**. `description`의 전달 수단 문구만 "Kafka 토픽, 키 = userId" → "Redis 스트림 `place.review-created`, 필드 `payload` = 이 스키마의 JSON"으로 바뀐다
- 개발 환경: Kafka 컨테이너, 호스트 포트 `127.0.0.1:9094`, `kafka` profile, `kafkadata` 볼륨, 환경변수 `PLACE_KAFKA_BOOTSTRAP`·`RC_KAFKA_BOOTSTRAP`이 사라진다
- 로그 필드: worker 로그의 `partition`·`offset`이 `streamId`(스트림 엔트리 ID, 예 `1765250000000-0`)로 바뀐다 ([infra-json-logging.md](infra-json-logging.md)). 메시지 이름(`review event applied`·`skipped`·`retry`, place `review event publish failed`)과 `lagMs`는 그대로라 대시보드 쿼리는 바뀌지 않는다

## 목적
지금 규모(이벤트 1종, 토픽 1개, 사용자 거의 없음)에 맞게 이벤트 전달을 **이미 쓰는 Redis의 Streams**로 옮겨, 배포 목표(Lightsail 2GB, 앱 합계 1.5GiB)에서 가장 큰 부담인 Kafka JVM(개발 측정 300~350MiB, 운영 예산 320MiB)을 없앤다. 기획서 구조(place → 이벤트 버퍼 → 별도 worker 프로세스, worker가 죽어도 이벤트 보관, 최소 한 번 소비 + `eventId` 멱등)는 그대로 지킨다. 헥사고날 port(`ReviewEventPublisher`, `ApplyReviewEventUseCase`)는 그대로 두고 **어댑터만 교체**한다.

## 결정: Redis Streams로 바꾼다 (승인 질문 1)

| 기준 | Kafka 유지 (지금) | **Redis Streams (추천)** | RabbitMQ | NATS JetStream | PG 아웃박스 |
|---|---|---|---|---|---|
| 추가 메모리 | 컨테이너 300~350MiB(개발, `-Xmx512m`), 운영 예산 320MiB(`-Xmx192m`, 미측정) | **추가 컨테이너 0**. 스트림 1만 건 상한이면 수 MB (추정) | 컨테이너 100~150MiB (Erlang VM, 추정) | 컨테이너 20~50MiB (Go, 추정) | 추가 컨테이너 0, 대신 릴레이 코드 |
| 운영 부담 | KRaft 설정 10여 개, `CLUSTER_ID`, 리스너 3개, 토픽 생성 빈, 볼륨 | Redis 하나만 관리 (이미 볼륨·AOF 예정). 장애점이 Redis 하나로 모인다(아래 위험) | 새 브로커 + 관리 UI·사용자 설정 | 새 서버 + 스트림·소비자 정의 | 테이블·릴레이 루프·정리 작업을 직접 운영 |
| 기획서 구조 (버퍼, worker 분리, 최소 한 번) | 그대로 | 그대로 (소비자 그룹, PEL, `XACK`) | 그대로 (큐 + ack) | 그대로 (durable consumer + ack) | 발행 유실이 사라지는 대신 place가 recommend 쪽 전달까지 책임 (HTTP 릴레이 또는 worker가 place DB를 읽음 → DB 분리 원칙 위반) |
| 발행 유실 | 커밋 후 비동기, 브로커 장애 시 유실(허용, 6일차 결정 2) | 같음: 커밋 후 발행, Redis 장애 시 유실 | 같음 | 같음 | **없음** (리뷰와 같은 트랜잭션) |
| 변경 범위 | 0 | place 어댑터 1개 + 설정 삭제, worker 메시지 소스 1개, compose·테스트·문서. 1~1.5일 (사람 기준, 아래) | 양쪽 새 클라이언트 + 브로커 + compose | 양쪽 새 클라이언트 + 서버 + compose | place 테이블·릴레이, recommend 수신 엔드포인트 또는 교차 DB 읽기, 정리 배치 |
| 포트폴리오 설명 | "Kafka 써 봤다" (이름값은 가장 큼) | "규모에 맞게 Kafka → Redis Streams로 줄였고, port 덕분에 어댑터만 바꿨다". 소비자 그룹·PEL·재처리(`XAUTOCLAIM`)를 직접 다룬다. Kafka 도입·제거 이력이 문서에 남는다 | 큐 모델 설명 가능, 새 이야기는 적음 | 가볍지만 국내 인지도 낮음 | 신뢰성 설계(유실 0) 이야기는 가장 강함, 범위가 가장 큼 |
| 2GB 예산 적합 | 가장 부담 (예산의 약 21%) | **가장 유리** | 중간 | 유리 | 유리 |

- 추천 이유: 메모리를 가장 많이 줄이면서 새 구성 요소를 하나도 늘리지 않는다. 이미 운영하는 Redis에 영속(AOF)이 들어가므로 "worker가 죽어도 이벤트가 남는다"를 유지한다. 발행 신뢰성 수준(커밋 후 발행, 장애 시 유실)은 지금과 같아 새로 잃는 보장이 없다
- 버린 대안 요약: Kafka 유지(2GB에서 메모리 부담이 가장 큼, 지금 규모에 오버스펙), RabbitMQ·NATS(Kafka보다 가볍지만 컨테이너가 여전히 하나 늘고, 양쪽 클라이언트를 새로 써야 한다), PG 아웃박스(유실은 없애지만 범위가 가장 크고 서비스 간 DB 분리 원칙과 충돌. 유실 제거가 필요해지면 Streams 위에 place 아웃박스를 얹는 방식으로 나중에 할 수 있다, 비범위)
- Kafka를 개발에서만 남기는 이중 어댑터는 하지 않는다: 두 어댑터·두 통합 테스트를 계속 유지해야 하고, 운영과 개발의 전달 수단이 달라진다

## 동작

### 스트림
| 항목 | 값 |
|---|---|
| 키 | `place.review-created` (이벤트 이름·계약 파일명과 같다. `api.md` 규칙 `<도메인>.<이벤트>`. 기존 Redis 키 접두사 `place:`(타일 캐시)·`rc:`(모델)와 겹치지 않는다) (승인 질문 2) |
| Redis | place 타일 캐시·recommend 모델과 **같은 인스턴스·DB 0** (`redis://redis:6379/0`) |
| 엔트리 ID | Redis 자동 생성(`*`, `<밀리초>-<순번>`) |
| 필드 | `payload` 하나 = 계약 스키마의 JSON 문자열(UTF-8). 지금 Kafka 값과 바이트 단위로 같은 형식 (승인 질문 3) |
| 길이 제한 | 발행마다 `XADD place.review-created MAXLEN ~ 10000 * payload <json>` (근사 트리밍). 1만 건 × 약 250B ≈ 수 MB. 설정 `place.events.stream-max-len`(기본 10000) (승인 질문 4) |
| 보존 의미 | Kafka의 "7일"이 아니라 "최근 약 1만 건". worker가 오래 멈춘 동안 1만 건을 넘게 쌓이면 가장 오래된 미처리 엔트리가 잘린다 (아래 "잘린 엔트리") |
| 순서 | 스트림 하나 = 전체 순서 하나. worker가 1개라 같은 유저 이벤트도 순서대로 처리된다 (Kafka의 `userId` 키 파티션 대체). worker 여러 개로 늘리면 유저 단위 순서는 보장되지 않는다 (비범위) |
| 생성 | 첫 `XADD`가 스트림을 만들고, worker가 기동 시 `XGROUP CREATE ... MKSTREAM`으로 그룹을 만든다. place의 토픽 생성 빈(`KafkaTopicConfig`)은 삭제 |

### 발행 (place, `adapter/out/messaging`)
- `ReviewKafkaPublisher` → **`ReviewStreamPublisher`** 로 교체. port `ReviewEventPublisher` 시그니처·"실패는 삼키고 리뷰 등록을 실패시키지 않는다" 의미는 그대로. 서비스 쪽 호출 위치(커밋 후)도 그대로
- 구현: 기존 `spring-boot-starter-data-redis`(타일 캐시가 이미 씀)의 `StringRedisTemplate`로 `XADD`. JSON 직렬화 함수(`toJson`, `requestId`를 MDC에서 읽어 넣기)는 지금 코드를 그대로 옮긴다
- **동기 호출 + 짧은 타임아웃** (승인 질문 5): Kafka 때는 프로듀서 버퍼에 넣고 콜백으로 실패를 받았지만, `XADD`는 왕복 1회(로컬 1ms 미만)라 요청 스레드에서 바로 호출하고, 예외를 잡아 `WARN review event publish failed`(`eventId`, `reviewId`, `reason`)로 남긴다. 지연 상한은 기존 Redis 명령 타임아웃 `200ms`(타일 캐시와 같은 연결 설정, `application.yaml spring.data.redis.timeout`). 프로듀서 스레드가 없어지므로 MDC를 콜백 스레드로 옮기는 `withRequestId`는 필요 없다
- port의 KDoc 문구 "비동기로 발행한다"는 "커밋 후 발행한다. 실패(Redis 다운·타임아웃)는 어댑터가 로그로 남기고 삼킨다. 지연 상한은 Redis 명령 타임아웃"으로 고친다 (시그니처 변경 없음)
- 삭제: `KafkaTopicConfig`, `spring.kafka.*` 설정, 의존성 `spring-boot-starter-kafka`·`spring-boot-starter-kafka-test`·`testcontainers-kafka`

### 소비 (recommend-worker, `adapter/inbound/messaging`)
- 바뀌는 것은 **메시지 소스**(`KafkaMessageSource` → `RedisStreamMessageSource`, `wiring.py`)와 메시지 식별자뿐이다. `ReviewEventConsumer`의 정책(파싱 실패·연결 오류 무한 재시도·예상 못 한 예외 3회 후 건너뜀·처리 후 확인)과 `ApplyReviewEventService`(fold-in)는 그대로
- `Message`: `partition`·`offset` → `stream_id: str`. 로그 필드도 `streamId`로. `commit(message)` → `XACK place.review-created recommend-worker <id>`
- 클라이언트: `redis.asyncio`(redis-py에 포함, 새 의존성 없음)로 블로킹 읽기를 이벤트 루프 안에서 한다. 서비스의 DB·Redis 동기 어댑터와 `asyncio.to_thread`는 그대로. 소스용 연결은 `socket_timeout`을 블로킹 시간보다 길게 따로 둔다(블록 2초, 소켓 타임아웃 10초)
- 그룹·소비자 이름: 그룹 `recommend-worker`(지금 Kafka 그룹 이름과 같음), 소비자 이름 `RC_WORKER_CONSUMER`(기본 `worker-1`. 고정 이름이라 재시작해도 자기 PEL을 이어받는다)
- 루프:
  1. 기동: `XGROUP CREATE place.review-created recommend-worker 0 MKSTREAM` — 이미 있으면(`BUSYGROUP`) 무시. 시작 ID `0`은 Kafka `auto_offset_reset=earliest`와 같은 뜻(worker가 처음 뜨기 전에 쌓인 이벤트도 처리)
  2. **자기 미확인분 먼저**: `XREADGROUP GROUP recommend-worker <me> COUNT 1 STREAMS place.review-created 0`을 빈 결과가 나올 때까지 반복 (직전 실행에서 읽고 `XACK` 못 한 엔트리. 최소 한 번)
  3. **새 엔트리**: `XREADGROUP ... COUNT 1 BLOCK 2000 STREAMS place.review-created >` — 하나씩 처리 후 `XACK`
  4. **주인 잃은 미확인분 회수**: 60초마다 `XAUTOCLAIM place.review-created recommend-worker <me> 60000 0-0 COUNT 10` — 다른 소비자 이름(이름을 바꿔 띄웠거나 컨테이너 이름이 달라진 경우)의 PEL에서 60초 넘게 멈춘 엔트리를 가져와 처리 (승인 질문 6)
  5. SIGTERM: 지금처럼 처리 중인 메시지를 마치고 확인한 뒤 종료. 인프라 재시도 중이면 확인 없이 종료 → 다음 기동의 2단계에서 다시 처리
- **잘린 엔트리**: `MAXLEN`으로 이미 지워진 엔트리가 PEL에 남아 있으면 `XREADGROUP ... 0`은 값이 없는(nil) 엔트리를, `XAUTOCLAIM`(Redis 7)은 "삭제된 ID 목록"을 돌려준다. 이 경우 `WARN review event skipped`(`reason=trimmed`, `streamId`)를 남기고 `XACK`한다 (값이 없어 복구 불가. 해당 리뷰는 `interaction`에 들어가지 않는다 — 발행 유실과 같은 한계)
- Redis 연결 오류(소스 쪽 읽기·확인): 지금 서비스의 연결 오류와 같이 지수 백오프(1, 2, 4 … 최대 30초)로 다시 연결해 이어서 읽는다. 프로세스를 끝내지 않는다 (`restart: unless-stopped`는 유지)
- 설정 삭제: `RC_KAFKA_BOOTSTRAP`, `consumer_options`, `METADATA_MAX_AGE_MS`, `_LogAssignment`. 의존성 `aiokafka` 삭제. 기동 로그는 `recommend-worker started: stream=place.review-created group=recommend-worker consumer=worker-1`
- 멱등: 그대로 `interaction.event_id` 유일 인덱스 + `ON CONFLICT DO NOTHING` (계약의 `eventId` 유지). 재처리(2·4단계)로 같은 이벤트가 두 번 와도 행은 1개, fold-in은 같은 결과

### Redis 영속·메모리와의 관계
- **순서 의존**: 이 전환은 `infra-runtime-hardening`(Redis 이름 있는 볼륨 + AOF everysec)이 develop에 **먼저 병합된 뒤** 구현한다. 영속이 없으면 `docker compose down`/`up` 때 스트림·소비자 그룹·PEL이 모두 사라져 미처리 이벤트가 유실되고, 그룹이 없어져 worker 기동 1단계가 다시 만든다 (지금 Kafka는 `kafkadata` 볼륨으로 이를 막고 있다). 두 브랜치를 동시에 진행한다면 이 스펙의 구현 브랜치를 hardening 병합 후 develop에서 딴다
- AOF everysec: Redis 프로세스가 죽으면 최대 약 1초의 `XADD`·`XACK`가 사라진다. `XADD`가 사라지면 그 이벤트 유실(발행 유실과 같은 등급), `XACK`가 사라지면 재처리(멱등이라 무해)
- **maxmemory·축출 정책** (승인 질문 7):
  - 승인된 hardening 결정 2는 "`maxmemory` 없음"이다. 이 상태에서는 축출이 없어 스트림이 지워질 일이 없다 (메모리는 `MAXLEN`으로 묶는다)
  - 그러나 `infra-deploy-vm.md` 초안의 메모리 예산 표는 `redis: maxmemory 128mb`를 적었다. 둘이 어긋나 있다. 이 상한을 넣는다면 정책은 반드시 다음 둘 중 하나여야 한다:
    - **`volatile-lru` (추천)**: TTL이 있는 키(타일 캐시 `place:tile:v1:*`, TTL 600초)만 축출한다. 모델 hash(`rc:model:*`)와 스트림은 TTL이 없어 **절대 축출되지 않는다**. TTL 없는 데이터만으로 상한을 넘으면 쓰기(`XADD`·`HSET`)가 `OOM` 오류로 실패한다 → place는 발행 실패 WARN, worker는 연결 오류가 아니므로 3회 후 건너뜀. 즉 "조용히 지워짐" 대신 "로그에 보이는 실패"
    - `noeviction`: 아무것도 축출하지 않고 상한에서 모든 쓰기가 실패한다. 타일 캐시 쓰기도 실패해 캐시가 BYPASS로 떨어진다
  - **금지**: `allkeys-lru`·`allkeys-lfu`·`allkeys-random` (스트림·모델 hash를 지울 수 있다), `volatile-*`를 쓰면서 스트림이나 모델 키에 TTL을 거는 것
  - 이 문서는 개발 compose의 Redis 설정을 바꾸지 않는다 (hardening 결정 유지). 운영 override에 상한을 넣을 때 위 규칙을 따르도록 `infra-deploy-vm.md`에 반영한다 (팀장)
- 위험: Redis 하나가 캐시·모델·이벤트 버퍼를 모두 맡는다. Redis 장애 동안 추천은 지금처럼 `popularity` 폴백, 타일은 BYPASS, 리뷰 이벤트는 발행 유실(리뷰 자체는 201로 저장). 지금은 Kafka 장애와 Redis 장애가 따로였지만, 단일 VM에서는 어차피 같은 호스트라 실질 차이는 작다

### compose
| 대상 | 변경 |
|---|---|
| `kafka` 서비스 | 삭제 (`profiles: ["app", "kafka"]`, 환경변수, healthcheck, `127.0.0.1:9094` 포트 모두) |
| `kafkadata` 볼륨 | 삭제. 기존 개발 PC의 볼륨은 `docker volume rm <프로젝트>_kafkadata`로 지우라고 README에 한 줄 |
| `place` | `PLACE_KAFKA_BOOTSTRAP` 삭제, `depends_on`에서 `kafka` 삭제 (`redis: service_healthy`는 이미 있음) |
| `recommend-worker` | `RC_KAFKA_BOOTSTRAP` 삭제, `RC_WORKER_CONSUMER: worker-1` 추가(기본값과 같지만 명시), `depends_on`에서 `kafka` 삭제 (`redis`·`postgres`·`recommend` 유지). `restart: unless-stopped` 유지 |
| `kafka` profile | 없어진다 (`--profile kafka` 사용법 README에서 삭제) |
- 기동 순서: place가 worker보다 먼저 `XADD`해도 스트림이 생기고, worker는 시작 ID `0`으로 그룹을 만들어 그 이벤트부터 처리한다 (토픽 생성 경합 없음)

### 종단 스크립트 `infra/e2e/review_changes_recommend.sh`
- 유지. 1~9단계와 로그 검사(`review event applied` 정확히 1줄)는 그대로 통과해야 한다. 주석의 Kafka 언급과 근거 문서 링크만 이 문서로 바꾼다
- 추가 10단계 (버퍼 확인, 승인 질문 8): `recommend-worker`를 멈추고 → 4번째 음식점에 리뷰 → `XLEN`이 1 늘고 `XPENDING`은 그대로 → worker를 다시 켜고 최대 15초 안에 `interaction` REVIEW 행이 4가 된다
- 추가 11단계: 처리가 끝난 뒤 `XPENDING place.review-created recommend-worker`의 미확인 수가 0

### 관측
- 로그: 위 "외부에 보이는 변경 목록"의 `partition`/`offset` → `streamId`. 새 `reason=trimmed`. 기동 로그 문구 변경. 대시보드(`infra/observability/gen_dashboard.py`)는 메시지 이름과 `lagMs`만 쓰므로 수정 없음 (확인 항목으로만)
- 지표: Kafka 컨슈머 지연 지표는 원래 수집하지 않았다. 대체로 `XLEN`·`XPENDING` 수동 확인 명령을 README에 둔다. Prometheus Redis exporter·스트림 길이 패널은 비범위 (메모리 예산 때문에 추가 컨테이너를 늘리지 않는다)
- Alloy 수집 대상에서 kafka 컨테이너 로그가 사라진다 (설정 변경 없음, 프로젝트 컨테이너 자동 수집)

## 인수 조건

### 계약 (단위)
- [ ] Given `contracts/events/place.review-created.json` Then 스키마 본문(`required`, `properties`, `additionalProperties`)이 전환 전과 같고 `description`에 `Kafka`가 없다. 기존 계약 검증 테스트(예시 통과, `rating: 6`·`userId: 0`·`eventId` 누락 실패)가 그대로 통과한다

### place — 발행 어댑터 (Testcontainers Redis, 기존 `TestcontainersConfig` 재사용)
- [ ] Given `ReviewCreated` 1건과 MDC `requestId=gw-1` When `ReviewStreamPublisher.publish` Then 스트림 `place.review-created`에 엔트리 1개, 필드는 `payload` 하나이고 그 값이 계약 스키마를 통과하며 `requestId == "gw-1"`, `eventId`·`reviewId`·`userId`·`restaurantId`·`rating`·`occurredAt`이 이벤트와 같다
- [ ] Given MDC에 `requestId` 없음 Then `payload`에 `requestId` 키가 없다
- [ ] Given `stream-max-len=100`으로 설정하고 1,000건 발행 Then `XLEN`이 100 이상 300 이하다 (근사 트리밍이라 상한은 노드 크기만큼 여유)
- [ ] Given Redis 컨테이너를 멈춘(pause) 상태 When `publish` Then 예외가 밖으로 나오지 않고, 0.5초 안에 반환하며, `WARN` 로그 `review event publish failed`에 `eventId`·`reviewId`·`reason`이 있다
- [ ] Given place 소스 When `kafka`를 검색(`grep -ri kafka src/main build.gradle.kts`, `application.yaml`) Then 결과가 없다
- [ ] (기존 유지) application 테스트: 저장 후 발행 순서, 발행 예외가 등록을 실패시키지 않음 — 수정 없이 통과

### recommend-worker — 컨슈머 루프 (메시지 소스 fake, 기존 `test_review_consumer.py` 수정)
- [ ] Given 정상 메시지 3개 Then 서비스 3회 호출, 각 처리 **뒤** `ack(stream_id)` (순서: 처리 → 확인)
- [ ] Given 파싱 불가 메시지 Then 서비스 호출 없이 확인되고, `review event skipped`에 `reason=poison`, `streamId`가 있다 (`partition`·`offset` 키는 없다)
- [ ] Given 연결 오류 2번 뒤 성공 Then 같은 메시지로 3회 호출, 그 사이 확인 없음
- [ ] Given 예상 못 한 예외 계속 Then 3회 뒤 확인하고 다음으로
- [ ] Given 값이 없는(잘린) 메시지 Then 서비스 호출 없이 확인, `reason=trimmed`

### recommend-worker — 스트림 소스 (Testcontainers Redis + Postgres, `tests/integration/test_worker_kafka.py`를 `test_worker_stream.py`로 교체)
- [ ] Given 그룹이 없는 상태에서 엔트리 2개(같은 `eventId` 중복 포함)를 먼저 `XADD` When worker 기동 Then 그룹이 생기고(`XINFO GROUPS`), `interaction`에 1행, `XPENDING` 미확인 0
- [ ] Given 그룹이 이미 있는 상태 When worker를 다시 기동 Then `BUSYGROUP` 오류 없이 뜬다
- [ ] Given 소비자 `worker-1`이 엔트리를 읽고 확인하지 않은 채 종료(테스트에서 `XREADGROUP`만 직접 호출) When worker(`worker-1`) 기동 Then 그 엔트리를 처리하고 확인한다 (자기 PEL 먼저)
- [ ] Given 다른 소비자 `old`의 PEL에 60초 넘게 멈춘 엔트리(테스트는 `min-idle`을 짧게 주입) When worker의 회수 주기 Then `worker-1`이 가져와 처리·확인한다
- [ ] Given `MAXLEN`으로 잘린 엔트리가 PEL에 남은 상태 When 회수 Then `reason=trimmed` 로그 후 PEL에서 빠진다
- [ ] Given 처리 중 Redis 컨테이너를 pause 후 3초 뒤 unpause Then worker 프로세스가 살아 있고, 그 뒤 새 엔트리를 처리한다
- [ ] Given rc 소스 Then `aiokafka` import가 없고 `pyproject.toml`에 `aiokafka`가 없다

### compose·종단 (테스터 재실행, hardening 병합 후 develop 기준)
- [ ] Given `docker compose --env-file .env.example --profile app config` Then `kafka` 서비스, `kafkadata` 볼륨, `9094` 포트, `KAFKA_` 환경변수가 없다. `sh infra/compose_check.sh`(hardening) 통과
- [ ] Given 빈 볼륨 When `--profile app up -d --build --wait` Then 모든 서비스 healthy(worker는 실행 중), worker 기동 로그에 `stream=place.review-created group=recommend-worker consumer=worker-1`
- [ ] Given 학습 완료 When `sh infra/e2e/review_changes_recommend.sh` Then 1~11단계 모두 `ok`, 종료 코드 0 (10: worker 정지 중 리뷰가 재기동 후 반영, 11: 미확인 0)
- [ ] Given worker를 멈추고 리뷰 1건 → `docker compose restart redis` → worker 시작 Then 그 리뷰가 `interaction`에 들어간다 (AOF로 스트림·그룹이 남음)
- [ ] Given 같은 기동 상태 When `docker stats --no-stream` Then 전환 전 기록(kafka 300~350MiB 포함) 대비 합계 감소를 README에 기록한다 (수치는 기록만), `redis` 메모리 증가는 10MiB 미만
- [ ] Given obs profile When `sh infra/observability/smoke.sh` Then 통과하고, 대시보드 worker 처리량·`lagMs` 패널에 종단 실행 데이터가 보인다
- [ ] Given `sh gateway/smoke.sh` Then 통과 (리뷰 경로 회귀 없음)

## 비범위
- 발행 유실 제거(트랜잭셔널 아웃박스), DLQ 스트림, 정확히 한 번 (6일차 결정 2 유지)
- worker 다중 인스턴스와 그때의 유저 단위 순서 보장 (스트림 키를 유저 해시로 나누는 등)
- Redis 인증·TLS, Redis Sentinel/Cluster
- 스트림 지표 수집(Redis exporter), 알림
- 클릭/방문 이벤트, 리뷰 수정·삭제 이벤트
- 운영 compose override의 Redis `maxmemory` 값 결정 (배포 스펙 몫. 이 문서는 정책 제약만 정한다)

## 결정 사항
| # | 결정 (추천) | 이유 | 버린 대안 |
|---|---|---|---|
| 1 | Kafka → **Redis Streams** | 위 비교표. 추가 컨테이너 0, 2GB 예산에서 약 320MiB 절약, 보장 수준 동일 | Kafka 유지, RabbitMQ, NATS JetStream, PG 아웃박스, 개발만 Kafka 이중 어댑터 |
| 2 | 스트림 키 `place.review-created` | 이벤트 이름·계약 파일명과 같아 찾기 쉽고, 기존 키 접두사(`place:`, `rc:`)와 구분된다 | `place:events:review-created`(키 접두사 규칙에 맞지만 이벤트 이름과 달라진다), `stream:review` |
| 3 | 필드 `payload` 하나 = 계약 JSON | 계약·파서(`parse_review_created(bytes)`)·직렬화 코드를 그대로 쓴다. 스키마 검증이 한 곳 | 계약 필드를 스트림 필드로 펼치기(타입이 모두 문자열이 되어 계약 검증을 다시 짜야 함) |
| 4 | `MAXLEN ~ 10000` | 메모리 상한이 명확(수 MB)하고, 지금 규모에서 worker가 며칠 멈춰도 1만 건을 넘기 어렵다 | `MINID ~ <7일 전>`(Kafka 보존과 같은 뜻이지만 발행자가 시각을 계산해야 하고 메모리 상한이 없다), 트리밍 없음(무한 증가), `XACK` 후 `XDEL`(소비자 그룹을 늘리면 다른 그룹 몫을 지운다) |
| 5 | 발행은 커밋 후 **동기 `XADD` + 200ms 명령 타임아웃**, 실패는 WARN 후 삼킴 | 왕복 1회라 비동기 버퍼가 필요 없고 코드가 줄어든다(MDC 콜백 처리 삭제). 지연 상한이 기존 Redis 타임아웃으로 정해진다 | 별도 실행기에서 비동기 발행(Kafka 때와 같은 "응답을 기다리지 않음"이지만 스레드 풀·종료 처리 코드가 늘고 이득이 작다), 리액티브 템플릿(새 의존·스타일) |
| 6 | 고정 소비자 이름 + 기동 시 자기 PEL 먼저 + 60초 `XAUTOCLAIM` | 단일 worker에서 재시작 재처리가 자기 PEL로 끝난다. 이름이 바뀐 경우까지 `XAUTOCLAIM`이 막는다 | 컨테이너 호스트명을 소비자 이름으로(재시작마다 PEL이 고아가 되어 `XAUTOCLAIM`에만 의존), `XAUTOCLAIM` 없음(이름 변경 시 영구 미처리) |
| 7 | Redis `maxmemory`는 지금처럼 없음. 넣는다면 `volatile-lru`만 허용, 스트림·모델 키에 TTL 금지 | 축출이 스트림·모델을 조용히 지우는 것을 막는다 | `allkeys-lru`(데이터 손실), `noeviction`(타일 캐시까지 쓰기 실패) |
| 8 | 종단 스크립트에 "worker 정지 중 리뷰 → 재기동 후 반영"(10단계) 추가 | 이벤트 버퍼를 쓰는 이유(worker가 죽어도 이벤트 보관)를 자동으로 증명한다. Kafka 때는 수동이었다 | 기존 9단계만 유지 |
| 9 | 시작 ID `0`, 그룹은 worker가 `MKSTREAM`으로 생성 | Kafka `earliest`와 같은 뜻, 기동 순서 경합 없음. 발행자는 `XADD`만 하면 된다 | `$`(worker 첫 기동 전 이벤트 유실), place가 그룹 생성(소비자 이름을 발행자가 알게 됨) |

## 문서 이탈 (근거 위치) — 팀장이 고칠 곳
| 문서 | 어긋남 | 고칠 내용 |
|---|---|---|
| [infra-kafka-events.md](infra-kafka-events.md) | "결정: Kafka를 도입한다", 토픽 표, compose 표, `kafka` profile, 인수 조건의 kafka 항목 | 상단 상태에 "대체됨 (2026-12-xx, [infra-redis-streams-events.md](infra-redis-streams-events.md)): 전달 수단·토픽·compose. 이벤트 스키마·종단 확인 절은 유효" 표시. 본문은 이력으로 둔다 |
| [place-review-create.md](place-review-create.md) | "Kafka 발행 어댑터 (`ReviewKafkaPublisher`)" 절, 프로듀서 설정(`acks=all` 등), 토픽 생성 `NewTopic`, 인수 조건 "adapter out — 발행 (Testcontainers Kafka 또는 `EmbeddedKafka`)", 흐름 3의 "비동기 발행, 응답을 기다리지 않는다" | 발행 어댑터를 `ReviewStreamPublisher`(동기 `XADD`, 200ms)로, 발행 인수 조건을 Redis로. 흐름 3 문구 "커밋 후 발행, 실패는 WARN 후 삼킴" |
| [recommend-worker-review-events.md](recommend-worker-review-events.md) | 실행 절의 `aiokafka` 컨슈머·오프셋 커밋, 실패 처리 표의 "커밋", 인수 조건 "(Kafka + Postgres + Redis)", adapter in 표의 aiokafka 루프, 의존성 표(`aiokafka`, Kafka 테스트 컨테이너), 로그 필드 `partition`·`offset` | 메시지 소스를 Redis Streams 소비자 그룹으로, "커밋" → "`XACK`", 통합 테스트를 Redis 스트림으로. 처리 정책·fold-in·멱등 절은 그대로 |
| [CLAUDE.md](../../CLAUDE.md) 원칙 10 | "이벤트 전달은 Kafka로 결정됨(6일차, `spec/features/infra-kafka-events.md`)" | "이벤트 전달은 Redis Streams(2026-12-xx, `spec/features/infra-redis-streams-events.md`, 6일차 Kafka에서 전환)" |
| 기획서 [seoul-restaurant-recsys-plan.md](../plan/seoul-restaurant-recsys-plan.md) | §3 아키텍처 그림 `K[(Kafka)]`, place 분리 이유 "Kafka 발행", 스택 `aiokafka`, "Kafka 소비는 … worker", 계약 "Kafka 메시지는 JSON", 리포 구조 `(profile) Kafka`, §9 "Kafka 도입 (2026-11-16 결정)"·"밀리면 빼는 순서 … Kafka" | 그림·문구를 Redis Streams로, §9에 "2026-12-xx Redis Streams로 전환(메모리)" 결정 한 줄 추가. 6일차 일정 행(완료 기록)은 이력이라 그대로 |
| [api.md](../convention/api.md) "이벤트 (Kafka)" 절 | 절 제목·"Kafka 메시지는 JSON", "토픽 이름" | "이벤트 (Redis Streams)": 스트림 키 = 이벤트 이름 `<도메인>.<이벤트>`, 엔트리 필드 `payload` = `contracts/events/*.json`의 JSON, 하위 호환 규칙 유지 |
| [architecture.md](../convention/architecture.md) | 계층 표 "Kafka 소비자", "Kafka 발행", 테스트 표 "Testcontainers: … Kafka" | "이벤트 소비자(Redis Streams)", "이벤트 발행", Testcontainers 목록에서 Kafka 삭제 |
| [infra-json-logging.md](infra-json-logging.md) | worker `review event skipped` 필드 `partition`, `offset`, 인수 조건 112행 | `streamId`, `reason`에 `trimmed` 추가 |
| [infra-observability.md](infra-observability.md), [infra-loadtest-k6.md](infra-loadtest-k6.md), [infra-compose-fullstack.md](infra-compose-fullstack.md), [infra-dockerize-services.md](infra-dockerize-services.md), [place-tile-cache.md](place-tile-cache.md), [recommend-als-training.md](recommend-als-training.md) | Kafka 언급(메모리 측정값 "kafka 300~350MiB", depends_on, 이력 문구 등) | 승인된 이력 문서라 본문은 두고, 현재 구성을 묻는 문장(메모리 근거 등)만 필요 시 각주. 일괄 수정 불필요 |
| [app-store-release-roadmap.md](../plan/app-store-release-roadmap.md) | R2 서버 메모리 근거 "Kafka 0.3~0.35GiB", R1 탈퇴 이벤트 "`auth.user-deleted` 토픽", "infra-kafka-events.md: 토픽 추가" | 탈퇴 이벤트도 같은 방식(스트림 `auth.user-deleted`)으로 바꿔 적는다. R1 스펙을 쓸 때 반영 |
| README | 상태 줄 "Kafka 이벤트", 아키텍처 그림 `Kafka place.review-created`, "Kafka는 6일차에 도입을 결정", 실행 절 "앱 … 과 Kafka까지", "리뷰 등록 → 추천 변화 (6일차, Kafka)" 절, Kafka 포트 9094·`--profile kafka` 안내, 한계 "브로커 장애 중 발행 실패" | Redis Streams로. 이력 한 줄("6일차 Kafka로 시작, 2026-12 메모리 예산 때문에 Redis Streams로 전환, port 덕에 어댑터만 교체")은 포트폴리오 서술로 남길 것을 추천. `XLEN`·`XPENDING` 확인 명령과 `kafkadata` 볼륨 삭제 안내 추가 |
| `feature/infra-runtime-hardening`의 `infra-deploy-vm.md` | 메모리 예산 표 `kafka ≤ 320MiB` 행, 구성 그림 `K[(kafka)]`, 공개 포트 표의 `kafka 9094`, 백업 절 "Kafka는 백업하지 않는다", `redis: maxmemory 128mb` | kafka 행 삭제(앱 합계 예산에 약 320MiB 여유), 그림·포트·백업 문구에서 Kafka 삭제, Redis 행에 "`maxmemory`를 넣으면 `volatile-lru`만, 스트림·모델 키 TTL 금지 ([infra-redis-streams-events.md](infra-redis-streams-events.md) 결정 7)". 이 예산 표의 `maxmemory 128mb`는 승인된 hardening 결정 2("maxmemory 없음")와도 어긋나 있다 |
| [infra-runtime-hardening.md](infra-runtime-hardening.md) | 결정 2 근거가 "모델 hash 보호"만 언급 | 고칠 필요는 없다. 스트림도 같은 이유로 보호된다는 점은 이 문서가 다룬다 |

## 태스크 순서와 견적 (**사람 기준**, 개발자 1명. 에이전트 기준 아님)
| 순서 | 태스크 | 견적 | 선행 |
|---|---|---|---|
| 0 | hardening 브랜치 develop 병합 (Redis 볼륨·AOF) | — (이미 구현됨, 병합만) | — |
| 1 | 계약 `description` 문구 수정 커밋 (`git.md`: 계약 먼저) | 0.25h | 0 |
| 2 | place: `ReviewStreamPublisher` TDD(Testcontainers Redis) → Kafka 어댑터·토픽 설정·의존성·`spring.kafka` 삭제, port KDoc 문구 | 2~3h | 1 |
| 3 | rc: `Message` 식별자 변경과 컨슈머 단위 테스트 수정 → `RedisStreamMessageSource`(그룹 생성, 자기 PEL, `XREADGROUP`, `XACK`, `XAUTOCLAIM`, 잘린 엔트리, 재연결) TDD → 통합 테스트 교체 → `aiokafka` 삭제 | 4~5h | 1 |
| 4 | compose에서 kafka 제거, worker 환경변수, 종단 스크립트 10·11단계, compose 검사 통과 | 1.5h | 2, 3 |
| 5 | 종단·smoke 2종·obs smoke 재실행, `docker stats` 전후 기록, README 갱신 | 1.5h | 4 |
| 6 | (팀장) 문서 이탈 표 반영 | 1h | 승인 후 언제든 |

합계 약 10~12시간 (사람 기준 1~1.5일). 2와 3은 병렬 가능하지만 1인 기준 순차.

**밀리면 뒤로**: `XAUTOCLAIM` 회수 주기(단일 worker·고정 이름이면 자기 PEL 처리로 대부분 해결) → 종단 11단계 → 잘린 엔트리 처리(로그만). **빼지 않는 것**: 소비자 그룹 + `XACK` 후 확인, 자기 PEL 재처리, `MAXLEN`, 종단 1~10단계, hardening 선행.

## 승인 질문
1. **Kafka → Redis Streams 전환** (추천: 전환. Kafka 결정 문서는 "대체됨"으로 이력 보존)
2. **스트림 키** `place.review-created` (추천) / `place:events:review-created`
3. **엔트리 필드** `payload` 하나에 계약 JSON (추천)
4. **길이 제한** `MAXLEN ~ 10000` (추천) / `MINID` 7일 / 다른 값
5. **발행 방식**: 커밋 후 동기 `XADD` + 200ms 타임아웃, 실패는 WARN 후 삼킴 (추천. 발행 신뢰성 수준은 6일차 결정 2와 같음) / 별도 실행기 비동기
6. **재처리**: 고정 소비자 이름 `worker-1` + 기동 시 자기 PEL + 60초 `XAUTOCLAIM` (추천)
7. **Redis 메모리 정책**: 개발은 `maxmemory` 없음 유지(hardening 결정 2). 운영에서 상한을 넣으면 `volatile-lru`만 허용, 스트림·모델 키 TTL 금지 (추천). 배포 초안의 `maxmemory 128mb`와 hardening 결정 2 중 무엇을 따를지도 함께 결정
8. **종단 스크립트에 "worker 정지 중 리뷰 → 재기동 후 반영"(10단계)·미확인 0(11단계) 추가** (추천)
9. **순서**: hardening 병합 → 이 전환 (추천: 필수 선행)

### 승인 결과 (2026-12-09, 사용자)
1~9 모두 추천안. 7번은 개발 `maxmemory` 없음 유지(hardening 결정 2를 따른다), 배포 초안의 `maxmemory 128mb`는 배포 작업 때 `volatile-lru` 조건으로 다시 정한다.

## 확신이 약한 부분
- **Spring Data Redis Streams API**: `StringRedisTemplate.opsForStream().add(MapRecord, XAddOptions)`로 `MAXLEN ~`(근사)를 한 번에 줄 수 있는지, `XAddOptions.maxlen(n).approximateTrimming(true)`의 정확한 이름과 도입 버전(Spring Boot 4.1이 쓰는 Spring Data Redis 4.x)은 확인하지 않았다. 안 되면 `redisTemplate.execute { it.streamCommands().xAdd(...) }` 또는 Lettuce 명령을 직접 쓴다. 구현 첫 단계에서 확인
- **redis-py 비동기 API**: `redis.asyncio.Redis.xgroup_create(name, groupname, id="0", mkstream=True)`, `xreadgroup(groupname, consumername, streams={key: ">"}, count=1, block=2000)`, `xack`, `xautoclaim(name, groupname, consumername, min_idle_time, start_id="0-0", count=10)`의 이름·인자와, Redis 7에서 `xautoclaim` 반환값(다음 시작 ID, 엔트리, **삭제된 ID 목록** 세 개)을 redis-py가 그대로 돌려주는지는 기억에 근거한다. 잘린 엔트리가 `XREADGROUP ... 0`에서 값 없는(nil) 엔트리로 오는 동작도 확인 필요
- 근사 트리밍 뒤 `XLEN` 범위(100 설정에 1,000건 발행 → 100~300): 스트림 노드 기본 크기(`stream-node-max-entries 100`)에 따른 추정이다. 측정 후 인수 조건 숫자를 고친다
- 메모리 수치: Kafka 300~350MiB는 6일차 개발 측정(`-Xmx512m`), 운영 320MiB는 예산값(미측정). RabbitMQ 100~150MiB, NATS 20~50MiB, 스트림 1만 건 수 MB는 측정하지 않은 추정
- `redis:7-alpine`의 정확한 마이너 버전(7.0 이상이면 `XAUTOCLAIM` 삭제 목록 반환)은 이미지 태그가 7 계열이라 충족한다고 보지만 확인하지 않았다
- 동기 `XADD`가 리뷰 등록 p95에 주는 영향은 측정하지 않았다 (로컬 1ms 미만 예상)
