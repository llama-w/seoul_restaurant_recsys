# 서비스 간 공통 규약

기획서 3.2의 규약을 구현 기준으로 풀어 쓴 문서. 언어와 상관없이 모든 서비스가 따른다.

## 경로와 버전
- 공개 API: `/api/v1/<리소스>` (리소스는 복수 명사: `places`, `reviews`). 게이트웨이는 `/api/v1/auth/**` → auth, `/api/v1/places/**` → place로 라우팅하고 서비스도 같은 경로를 쓴다
- 내부 API: `/internal/v1/...` (게이트웨이에 노출하지 않음)
- 헬스체크: `/health/live`, `/health/ready` (버전 없음)
- 하위 호환이 깨지는 변경만 `v2`로 올린다. 필드/파라미터 추가는 `v1` 안에서 한다

## 헤더
| 헤더 | 설명 |
|---|---|
| `X-User-Id` | 게이트웨이가 JWT 검증 후 주입. 내부 서비스는 이 값만 신뢰한다. 비로그인이면 없음 |
| `X-Request-Id` | 없으면 진입 서비스가 UUID로 생성. 모든 로그에 포함하고 하위 호출에 그대로 전달 |

## 응답 형식
헬스체크를 제외한 모든 응답은 `code`와 `result` 두 필드의 공통 래퍼로 내려준다.

```json
{ "code": 200, "result": { "items": [] } }
```
```json
{ "code": 400, "result": { "errorCode": "PLACE_INVALID_BBOX", "message": "bbox 형식이 올바르지 않습니다." } }
```
- `code`: HTTP 상태코드와 같은 숫자 (200, 201, 400, ...). HTTP 상태코드도 항상 정확히 내려서 게이트웨이, 모니터링, 캐시가 상태코드를 그대로 쓴다
- 서비스 코드는 `code`를 직접 쓰지 않고 응답 상태에서 만든다. 테스트는 모든 응답에서 `code == HTTP 상태`를 검증한다
- 성공: `result`에 데이터. 실패: `result`에 `{errorCode, message}`
- `errorCode`: `<서비스>_<사유>` 대문자 스네이크. 클라이언트는 `errorCode`로 오류 종류를 구분하고, `message`는 사람이 읽는 용도(바뀔 수 있음)
- 전역 예외 핸들러가 모든 오류(404, 405, 검증 오류, 예상하지 못한 예외)를 이 형식으로 변환한다. 예상하지 못한 예외는 `<서비스>_INTERNAL_ERROR`(500)로 응답하고 원인은 로그에만 남긴다
- 내부 예외 메시지나 스택트레이스는 응답에 노출하지 않는다
- `requestId`는 본문에 넣지 않고 응답 헤더 `X-Request-Id`로만 전달한다 (로그에도 같은 값을 남긴다)
- 헬스체크(`/health/*`)는 래퍼 없이 `{"status": "ok"}`로 응답한다
- 예외: gateway(Kong)가 업스트림 장애로 직접 내는 502/503/504는 Kong 기본 형식(`{"message": ...}`)이다. gateway가 만드는 401/404는 래퍼를 따른다 (`spec/features/gateway-kong.md`)

## 상태 확인
- `GET /health/live`: 프로세스 생존 여부
- `GET /health/ready`: DB, Redis 등 의존성 연결 가능 여부

## 로그
JSON 한 줄(stdout, 스택트레이스도 같은 줄). 필수 필드: `timestamp`(UTC ISO 8601, 밀리초), `level`, `service`, `requestId`, `message`. 상세는 [infra-json-logging](../features/infra-json-logging.md)
- `level`: `DEBUG`/`INFO`/`WARN`/`ERROR` 대문자 (파이썬 `WARNING`→`WARN`, `CRITICAL`→`ERROR`)
- `requestId`: 요청/이벤트 처리 중이 아니면 키를 뺀다 (빈 문자열 금지). 추가 필드는 평탄한 camelCase
- 요청 완료 로그: `message = "request completed"`, `method`, `path`(쿼리 제외), `status`, `durationMs`, 선택 `userId`. 5xx는 `ERROR`. `/health/*`, `/actuator/*`의 2xx는 남기지 않는다
- 남기지 않는 것: 요청/응답 본문, 헤더 전체, 쿼리스트링, 토큰, 비밀번호, 이메일

## 공간 데이터
- 저장 좌표계 SRID 4326 (경도, 위도 순서)
- bbox 파라미터: `bbox=minLng,minLat,maxLng,maxLat`
- 거리 계산은 미터 단위 좌표계로 변환 후 수행

## 이벤트 (Redis Streams)
- 2026-11-16 Kafka로 시작, 2026-12-09 Redis Streams로 전환 ([infra-redis-streams-events](../features/infra-redis-streams-events.md)). 발행은 port out 뒤에 두어 전달 방식을 바꿀 수 있게 한다.
- 스트림 키 = 이벤트 이름 `<도메인>.<이벤트>`, 엔트리 필드 `payload` = JSON, 스키마는 `contracts/events/*.json`
- 스트림 키 예: `place.visit-rating-changed`
- 스키마 변경은 하위 호환을 지킨다 (필드 추가만, 삭제/타입 변경 금지)

## DB
- 서비스별 데이터베이스 분리 (`auth`, `place`, `rc`). 한 Postgres 인스턴스를 공유하되 다른 서비스 DB는 접근하지 않는다
- 마이그레이션: auth/recommend는 Alembic, place는 Flyway(`src/main/resources/db/migration/V<번호>__<설명>.sql`)
- 테이블/컬럼은 `snake_case`, 시간은 `timestamptz` UTC

## API 문서화 결정
- 공개 API 문서는 각 서비스가 코드에서 생성한다: FastAPI는 자동 생성(`/openapi.json`), place는 springdoc. 생성본은 `contracts/openapi/<서비스>.yml`로 내보내 커밋한다.
- 손으로 쓰는 계약(contract-first)은 서비스 간 경계만 둔다: `contracts/openapi/recommend-internal.yml`(`/internal/v1/rank`), `contracts/events/*.json`. 구현 전에 먼저 작성하고 양쪽이 이를 기준으로 테스트한다.
- Spring REST Docs는 쓰지 않는다. Java/Kotlin 전용이라 폴리글랏 문서 체계와 맞지 않고, 이 프로젝트의 TDD는 MockMvc 슬라이스 테스트와 계약 스키마 검증으로 충족한다.
