# 이벤트 전달 결정 (Kafka) + 리뷰 이벤트 계약 + 6일차 종단 확인

- 서비스: infra, contracts (place 발행 / recommend-worker 소비)
- 관련 일차: 6일차 (1/4). 발행은 [place-review-create.md](place-review-create.md), 소비는 [recommend-worker-review-events.md](recommend-worker-review-events.md), 타일은 [place-tile-cache.md](place-tile-cache.md)
- 상태: 승인됨 (2026-11-16) → **대체됨 (2026-12-09, [infra-redis-streams-events.md](infra-redis-streams-events.md))**: 전달 수단·토픽·compose·kafka profile. 이벤트 스키마와 종단 확인 절은 그대로 유효. 본문은 이력으로 둔다

## 목적
기획서가 6일차로 미뤄 둔 "Kafka 도입 여부"를 정하고, place → recommend-worker 리뷰 이벤트의 계약과 compose 구성을 정한다. 6일차 완료 기준 "리뷰 등록 후 추천 결과가 바뀜"을 compose에서 재현하는 종단 절차도 여기 둔다.

## 결정: Kafka를 도입한다 (승인 질문 1번)
| 기준 | Kafka (추천) | HTTP `/internal/events` |
|---|---|---|
| 기획서 구조 | 그대로: place → Kafka → recommend-worker (API와 분리된 소비 프로세스) | worker가 HTTP 서버를 따로 열거나 API 프로세스가 이벤트를 받아야 한다. "api/worker 분리"(§3)가 흐려진다 |
| 실패 처리 | 브로커가 버퍼. worker가 죽어도 이벤트는 남고, 다시 뜨면 이어서 소비 | place가 재시도/보관을 직접 해야 한다. recommend가 죽어 있는 동안의 이벤트는 사라지거나 place에 아웃박스가 필요 |
| 일정 | compose 서비스 1개(이미 `kafka` profile로 이미지 있음), place `spring-kafka`, rc `aiokafka`(이미 의존성) | 계약 1개 + place HTTP 클라이언트 + rc 엔드포인트. 반나절 정도 덜 듦 |
| 포트폴리오 | "왜 비동기 이벤트로 나눴나"를 실제 구성으로 설명 가능. 기획서 아키텍처 그림과 일치 | 우선순위상 Kafka는 "밀리면 빼는 순서" 2번째 |
| 운영 부담 | KRaft 단일 노드, ZooKeeper 없음. 힙 상한 512MB(`KAFKA_HEAP_OPTS`)로 컨테이너 메모리 약 0.6~0.8GB 예상 | 없음 |

- 남은 일정에서 Kafka를 빼면 아낄 수 있는 것은 반나절 정도인데, 6일차의 나머지(리뷰 등록, fold-in, 종단 확인)는 어느 쪽이든 필요하다. 대신 **타일 캐시를 6일차 마지막 태스크로 두고 밀리면 7일차 오전으로 넘긴다** (아래 "태스크 순서")
- 미도입 대안(HTTP)으로 돌아가더라도 이벤트 스키마와 port out(`ReviewEventPublisher`)은 그대로 쓴다 (`api.md` 이벤트 절)

## 동작

### 토픽
| 항목 | 값 |
|---|---|
| 이름 | `place.review-created` (`api.md` 규칙 `<도메인>.<이벤트>`) |
| 파티션 / 복제 | 3 / 1 (단일 브로커) |
| 키 | `userId` 십진 문자열. 같은 유저의 이벤트 순서 보장 (fold-in이 유저 단위) |
| 값 | JSON (UTF-8), 아래 스키마 |
| 보존 | 기본(7일) |
| 생성 | place가 기동 시 `NewTopic` 빈으로 만든다 (토픽 소유자 = 발행자). 브로커 `auto.create.topics.enable=false` |

### 이벤트 스키마 `contracts/events/place.review-created.json` (JSON Schema 2020-12)
구현 첫 커밋으로 이 파일을 만든다 (`git.md`: 계약 먼저). 내용:

| 필드 | 타입 | 필수 | 설명 |
|---|---|---|---|
| `eventId` | string (uuid) | O | 발행 시 생성. 소비 멱등성 키 |
| `occurredAt` | string (date-time, UTC) | O | 리뷰 `created_at` |
| `reviewId` | integer ≥ 1 | O | place `review.id` |
| `userId` | integer ≥ 1 | O | `X-User-Id` |
| `restaurantId` | integer ≥ 1 | O | |
| `rating` | integer 1~5 | O | |
| `requestId` | string | X | 발행 요청의 `X-Request-Id`. 7일차 로그 검색용 |

- `additionalProperties: true`: 소비자는 모르는 필드를 무시한다 (하위 호환 규칙: 필드 추가만)
- 리뷰 본문(`content`)은 싣지 않는다. 추천에 쓰지 않고 개인 작성물을 이벤트 로그에 복제하지 않기 위함
- 예시: `{"eventId":"5b0c6f2e-8a1d-4c3b-9e7f-2d4a6b8c0e1f","occurredAt":"2026-11-16T03:12:45Z","reviewId":17,"userId":42,"restaurantId":913,"rating":5,"requestId":"gw-1"}`
- 양쪽 테스트가 이 파일을 읽어 검증한다: place는 발행 직렬화 결과를, rc는 역직렬화 입력 예시를 (아래 각 스펙)

### compose 변경
| 대상 | 변경 |
|---|---|
| `kafka` | `apache/kafka:3.9.0` 유지(이미 고정). `profiles: ["app", "kafka"]`. KRaft 단일 노드 환경변수(`KAFKA_NODE_ID=1`, `KAFKA_PROCESS_ROLES=broker,controller`, 리스너 `INTERNAL://kafka:9092`(컨테이너 간), `EXTERNAL://localhost:9094`(호스트 디버깅, `127.0.0.1:9094` 바인딩), `CONTROLLER://:9093`, 오프셋/트랜잭션 토픽 복제 1, `KAFKA_AUTO_CREATE_TOPICS_ENABLE=false`), KRaft 필수 설정(`CLUSTER_ID` 고정값, 리스너 보안 프로토콜 맵, 브로커 간·컨트롤러 리스너 이름, `KAFKA_CONTROLLER_QUORUM_VOTERS`, 트랜잭션 로그 min ISR 1, `KAFKA_LOG_DIRS`), 개발 편의 `KAFKA_GROUP_INITIAL_REBALANCE_DELAY_MS=0`(종단 대기 단축), 힙 `KAFKA_HEAP_OPTS=-Xmx512m -Xms256m`(개발 PC 메모리 부담 완화, 2026-11-16 사용자 코멘트). healthcheck `kafka-broker-api-versions.sh --bootstrap-server localhost:9092`. 데이터 볼륨 `kafkadata` |
| `place` | `PLACE_KAFKA_BOOTSTRAP=kafka:9092`. `depends_on: kafka(service_healthy)`, `redis(service_healthy)`(타일 캐시) |
| `recommend-worker` (신규) | recommend와 같은 `build`/이미지, `command: python -m app.adapter.inbound.messaging`, 환경변수 recommend와 같음 + `RC_KAFKA_BOOTSTRAP=kafka:9092`. `depends_on: kafka, postgres, redis (service_healthy)`, `recommend(service_healthy)`(Alembic 마이그레이션이 먼저 끝나야 함). 호스트 포트 없음. healthcheck 없음 (HTTP 서버가 없다). `restart: unless-stopped` (루프 밖 예외로 프로세스가 끝나도 소비가 이어지게, D6-T4 추가) |
| 기존 `kafka` 단독 profile | 유지 (Kafka만 띄워 개발할 때) |

- 이미지 `apache/kafka:3.9.0`을 유지하는 이유: 이미 고정돼 있고 KRaft 단일 노드가 된다. 4.x는 aiokafka와의 프로토콜 호환을 확인하지 않았다

### 태스크 순서 (6일차, 개발자 1명 기준)
| 순서 | 태스크 | 스펙 | 밀리면 |
|---|---|---|---|
| 1 | 이벤트 스키마 커밋 + compose Kafka/worker 골격 | 이 문서 | 빼지 않음 |
| 2 | place 리뷰 등록 + `restaurant_stat` 갱신 + 발행 | place-review-create | 빼지 않음 |
| 3 | recommend-worker 소비 → `interaction` → fold-in → Redis | recommend-worker-review-events | 빼지 않음 |
| 4 | 종단 스크립트 (아래) | 이 문서 | 빼지 않음 (완료 기준) |
| 5 | 타일 API + 캐시 + 리뷰 시 무효화 | place-tile-cache | **7일차 오전으로** (7일차 대시보드의 캐시 적중률에 필요하므로 7일차는 넘기지 않는다) |

## 종단 확인: 리뷰 등록 후 추천이 바뀐다
스크립트 `infra/e2e/review_changes_recommend.sh` (curl + jq, `gateway/smoke.sh`와 같은 형식: 항목별 `ok`/`FAIL`, 실패 시 종료 코드 1).

전제: `--profile app up -d --build --wait`, 음식점·합성 이벤트 적재, 학습 완료.
1. 새 이메일로 가입·로그인 (gateway `:9000`) → 토큰
2. `GET /api/v1/places/recommend?bbox=$BBOX&limit=20` → `strategy=popularity` 확인, 순서 저장 (L0)
3. 같은 bbox의 후보 중 학습 모델에 있는 음식점 3곳에 `POST /api/v1/places/{id}/reviews {"rating":5}` (토큰) → 각각 201. 음식점 고르기: `:8001/internal/v1/rank`에 후보를 넣어 학습된 합성 유저(`ALS_USER`)로 정렬했을 때 상위 3개 (모델에 벡터가 있음이 보장됨)
4. 최대 15초 동안 1초 간격으로 2를 다시 호출해 `strategy=als`가 될 때까지 기다린다
5. 확인: `strategy=als`이고 순서(L1)가 L0과 다르다
6. 같은 음식점에 같은 토큰으로 다시 리뷰 → `409`
7. 토큰 없이 리뷰 → `401 PLACE_AUTH_REQUIRED`
8. `rc` DB `interaction`에 이 유저의 `REVIEW` 3행, 각 `event_id`가 서로 다름 (`docker compose exec postgres psql`)
9. (중복 소비) `recommend-worker`를 재시작한 뒤 8의 행 수가 그대로 3

- "바뀜"을 신규 유저의 `popularity → als` 전환으로 보이는 이유: 기존 합성 유저는 이력이 수십 건이라 리뷰 1~3건으로 상위 순서가 바뀐다는 보장이 없다. 신규 유저는 첫 리뷰로 벡터가 생기므로 결정적으로 바뀐다
- 기존 유저 변화(이력 있는 유저의 순서 변화)는 수동 확인 항목으로만 둔다 (개발 토큰으로 합성 유저가 같은 업종 리뷰 다수를 남긴 뒤 상위 업종 비중이 늘었는지)

## 인수 조건
### 계약 (단위, 양쪽)
- [ ] Given `contracts/events/place.review-created.json` Then 유효한 JSON Schema이고, 위 예시가 통과하며 `rating: 6`, `userId: 0`, `eventId` 누락은 실패한다 (rc 테스트에서 `jsonschema`로 검사)
- [ ] (place 발행, rc 소비 각 스펙의 계약 검증 항목은 해당 스펙에)

### compose (테스터 재실행)
- [ ] Given 빈 볼륨 When `--profile app up -d --build --wait` Then kafka healthy, place가 `place.review-created`(파티션 3)를 만들었다 (`kafka-topics.sh --describe`)
- [ ] Given 같은 상태 Then `recommend-worker`가 떠 있고 로그에 컨슈머 그룹 `recommend-worker` 할당이 보인다
- [ ] Given kafka 컨테이너 When `docker compose exec kafka sh -c 'ps -o args= -C java'`(또는 `jcmd`)로 확인하면 Then JVM 인자에 `-Xmx512m -Xms256m`이 있다. `docker stats`의 kafka 메모리 사용량을 기록한다 (수치는 기록만)
- [ ] Given profile 없이 `up -d` Then postgres/redis만 뜬다 (기존 동작)
- [ ] Given `--profile kafka up -d` Then kafka만 추가로 뜬다
- [ ] Given 종단 스크립트 When 실행하면 Then 모든 항목 `ok`, 종료 코드 0 (**6일차 완료 기준**)

## 비범위
- 트랜잭셔널 아웃박스, 정확히 한 번(EOS), DLQ 토픽, 스키마 레지스트리 (승인 질문 2번)
- 클릭/방문 이벤트와 그 API (승인 질문 3번)
- Kafka 다중 브로커, 인증(SASL/TLS), 모니터링 UI(Kafka UI 등)
- k8s 배포

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| Kafka 도입 | 위 표. 기획서 아키텍처(api/worker 분리, worker 다운 시 버퍼)를 그대로 구현하고, 추가 비용이 반나절 수준 | HTTP `/internal/events`(아웃박스 없이는 recommend 다운 중 유실, worker 분리 원칙 흐림) |
| `apache/kafka:3.9.0` KRaft 단일 노드 | 이미 compose에 고정된 이미지, ZooKeeper 불필요 | Redpanda(가볍지만 이미지/도구가 하나 더 늘고 포트폴리오 설명이 Kafka와 달라짐), Bitnami 이미지(배포 정책 변경으로 태그 유지 불확실), Kafka 4.x(클라이언트 호환 미확인) |
| 키 = `userId` | 유저 단위 fold-in이라 같은 유저 이벤트가 순서대로 한 컨슈머에 간다 | `restaurantId`(유저 이벤트가 파티션에 흩어짐), 키 없음 |
| 파티션 3 | worker 수평 확장 여지를 보여 주되 단일 브로커에서도 부담 없음 | 1(확장 설명 불가), 더 많이(의미 없음) |
| 토픽은 place가 `NewTopic`으로 생성, 자동 생성 끔 | 소유자가 명시되고 오타 토픽이 생기지 않는다. 별도 init 컨테이너 불필요 | `kafka-init` 일회성 서비스, 자동 생성 허용 |
| 이벤트에 `content` 제외, `requestId` 포함 | 소비자에게 필요한 것만. `requestId`는 7일차 서비스 간 로그 검색에 필요 | 리뷰 전체 복제 |
| 신규 유저 `popularity → als`로 완료 기준 확인 | 결정적이고 자동화 가능 | 기존 유저의 순서 변화(비결정적, 리뷰 수에 따라 안 바뀔 수 있음) |
| 종단 스크립트 위치 `infra/e2e/` | 여러 서비스를 가로지르는 확인이라 특정 서비스 폴더에 두지 않는다 | `gateway/`(gateway 전용 스모크와 섞임), Bruno(대기/폴링 표현이 번거로움) |

## 승인 질문 (6일차 스펙 4개 공통 번호)
> 2026-11-16 사용자 승인: 1~8 모두 아래 추천안대로.

1. **Kafka 도입** (기획서 "6일차에 결정"). 추천: 도입
2. **발행 신뢰성 수준**: 리뷰 커밋 후 비동기 발행, 발행 실패는 로그만 남기고 유실 허용(리뷰는 201). 아웃박스·DLQ는 비범위. 추천: 이대로 (1주일 MVP, 유실 시 다음 학습 배치도 복구하지 못한다는 한계를 README에 적음)
3. **이벤트 종류**: 이번에는 리뷰만. 클릭은 클릭 API가 없고 완료 기준과 무관. 추천: 리뷰만
4. **`rc.interaction`에 `event_id` 컬럼 추가** (db-design 변경, worker 스펙). 추천: 추가 (멱등성 키)
5. **리뷰 등록 401을 place가 낸다** (gateway는 선택 인증 유지, place 스펙). 추천: place
6. **리뷰 시 `restaurant_stat` 갱신** (인기순이 id 순인 한계를 실제 리뷰부터 해소, place 스펙). 추천: 갱신
7. **타일 캐시가 밀리면 7일차 오전으로** (이 문서 태스크 순서). 추천: 허용
8. **추천 API는 이번에 타일 후보 캐시를 쓰지 않는다** (타일 스펙). 추천: 이대로

## 확신이 약한 부분
- `apache/kafka:3.9.0` 이미지의 환경변수 이름과 healthcheck 스크립트 경로(`/opt/kafka/bin/...`)는 기억에 기댄 것이다. 구현 첫 단계에서 확인
- Spring Boot 4.1의 `spring-kafka`(kafka-clients 4.x)와 3.9 브로커 조합은 호환된다고 알고 있지만 확인하지 않았다
- 종단 스크립트 4단계 대기 15초: worker 처리(DB 1행 + 유저 이력 조회 + 64차원 연립방정식 + Redis 1건)는 수십 ms로 예상하고, 컨슈머 그룹 재조정이 겹치면 수 초가 걸릴 수 있어 여유를 둔 값이다
