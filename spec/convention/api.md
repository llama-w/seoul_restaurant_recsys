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

## 오류 응답
```json
{ "code": "PLACE_NOT_FOUND", "message": "음식점을 찾을 수 없습니다.", "requestId": "..." }
```
- `code`: `<서비스>_<사유>` 대문자 스네이크. HTTP 상태코드는 의미에 맞게 사용
- 내부 예외 메시지나 스택트레이스는 응답에 노출하지 않는다

## 상태 확인
- `GET /health/live`: 프로세스 생존 여부
- `GET /health/ready`: DB, Redis 등 의존성 연결 가능 여부

## 로그
JSON 한 줄. 필수 필드: `timestamp`(UTC ISO 8601), `level`, `service`, `requestId`, `message`

## 공간 데이터
- 저장 좌표계 SRID 4326 (경도, 위도 순서)
- bbox 파라미터: `bbox=minLng,minLat,maxLng,maxLat`
- 거리 계산은 미터 단위 좌표계로 변환 후 수행

## 이벤트 (Kafka 도입 여부 미정)
- Kafka는 6일차에 도입 여부를 결정한다. 그 전까지는 이 절을 구현하지 않는다.
- 도입하지 않으면 place → recommend 이벤트 전달은 HTTP 호출(`/internal/events`)로 대체하고, 그 경우에도 아래 스키마와 port out 추상화는 그대로 쓴다.
- Kafka 메시지는 JSON, 스키마는 `contracts/events/*.json`
- 토픽 이름: `<도메인>.<이벤트>` (예: `place.review-created`)
- 스키마 변경은 하위 호환을 지킨다 (필드 추가만, 삭제/타입 변경 금지)

## DB
- 서비스별 데이터베이스 분리 (`auth`, `place`, `rc`). 한 Postgres 인스턴스를 공유하되 다른 서비스 DB는 접근하지 않는다
- 마이그레이션: auth/recommend는 Alembic, place는 Flyway(`src/main/resources/db/migration/V<번호>__<설명>.sql`)
- 테이블/컬럼은 `snake_case`, 시간은 `timestamptz` UTC

## API 문서화 결정
- 공개 API 문서는 각 서비스가 코드에서 생성한다: FastAPI는 자동 생성(`/openapi.json`), place는 springdoc. 생성본은 `contracts/openapi/<서비스>.yml`로 내보내 커밋한다.
- 손으로 쓰는 계약(contract-first)은 서비스 간 경계만 둔다: `contracts/openapi/recommend-internal.yml`(`/internal/rank`), `contracts/events/*.json`. 구현 전에 먼저 작성하고 양쪽이 이를 기준으로 테스트한다.
- Spring REST Docs는 쓰지 않는다. Java/Kotlin 전용이라 폴리글랏 문서 체계와 맞지 않고, 이 프로젝트의 TDD는 MockMvc 슬라이스 테스트와 계약 스키마 검증으로 충족한다.
