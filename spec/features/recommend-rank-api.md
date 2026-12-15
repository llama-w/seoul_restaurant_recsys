# 후보 재정렬 API (`/internal/v1/rank`)

- 서비스: recommend (`seoul_restaurant_recsys_rc`)
- 관련 일차: 4일차 (1/3). place 연동은 [place-recommend.md](place-recommend.md), 기동 구성은 [infra-compose-fullstack.md](infra-compose-fullstack.md)
- 상태: 승인 (2026-11-12)
- 선행: [recommend-als-training.md](recommend-als-training.md) (Redis 벡터 키 계약), 계약 [contracts/openapi/recommend-internal.yml](../../contracts/openapi/recommend-internal.yml)

## 목적
place가 넘긴 화면 후보 음식점 ID를 유저 벡터와 음식점 벡터의 내적 순으로 정렬해 돌려준다. 벡터가 없는 유저(콜드 스타트)와 학습 전 상태에서는 place가 준 순서(인기순)를 그대로 돌려준다.

## 문서와의 충돌 (먼저 읽을 것)
| 항목 | 기존 문서 | 이 스펙 | 처리 |
|---|---|---|---|
| 계약 경로 | `api.md` "API 문서화 결정"은 `contracts/openapi/recommend-internal.yml`(`/internal/rank`), 팀장 브리프는 `contracts/recommend-internal.yml` | 파일은 `contracts/openapi/recommend-internal.yml`, 경로는 `/internal/v1/rank` | `api.md`의 경로 규칙(`/internal/v1/...`)과 기획서 8절이 `/internal/v1/rank`이고 `features/README.md`도 `contracts/openapi/`를 쓴다. `api.md`의 `/internal/rank`는 오기로 보고 고칠지 승인 질문 4번 |
| 콜드 스타트 기준 | 기획서 5절 "기록이 N건 미만이면 인기순" | **유저 벡터가 Redis에 없으면** 인기순 | rank는 Redis만 읽고 `interaction`을 읽지 않는다. 학습에 쓰인 유저만 벡터가 있으므로 "기록 0건(학습 시점 기준)"과 같다. N ≥ 1 임계값은 근거가 없어 두지 않는다 (결정 사항) |
| rc 마이그레이션 | 학습 스펙은 `model_run`을 rc `schema.sql`, `interaction`은 `data/sim_users/schema.sql`이 임시 소유 | Alembic 도입, 두 테이블을 rc 첫 리비전으로 옮긴다 | 학습/평가/data-sim-load 스펙의 "4일차에 이관" 약속을 이행. 세 스펙의 해당 문장 갱신은 승인 후 팀장이 한다 |

## 동작

### 진입점
- `app/main.py`: FastAPI 앱 조립만 한다 (라우터, 예외 핸들러, `X-Request-Id` 미들웨어, Redis 클라이언트 주입). auth의 `main.py`/`errors.py`/`request_id.py` 패턴을 따른다
- 실행: `uv run fastapi dev app/main.py` (로컬), `uvicorn app.main:app --host 0.0.0.0 --port 8000` (컨테이너)
- 설정: `REDIS_URL`(기존 이름, 기본 `redis://localhost:6379/0`). API는 DB에 연결하지 않는다
- Redis 클라이언트는 프로세스당 1개(커넥션 풀), `decode_responses=False`, 소켓 타임아웃 100ms

### `POST /internal/v1/rank`
- 헤더 `X-User-Id`(필수, 양의 정수), 본문 `{"candidateIds": [101, 205, ...]}`
- `candidateIds`: 0~5000개 ([place-recommend-candidates.md](place-recommend-candidates.md), 2026-12-11), 각 원소는 양의 정수, 중복 없음. **순서에 의미가 있다**: place가 인기순으로 보낸다
- 처리 (`def` 엔드포인트, 스레드풀에서 실행. 내적은 CPU 연산이라 `async def`에 두지 않는다):
  1. `GET rc:model:current` → 없으면 **전략 `popularity`**, 입력 순서 그대로 반환 (학습 전)
  2. `HGET rc:model:{run}:users {userId}` → 없으면 **전략 `popularity`**, 입력 순서 그대로 (콜드 스타트)
  3. `HMGET rc:model:{run}:items {ids...}` → 점수 = 내적. 벡터가 없는 음식점(학습 이후 생긴 음식점 등)은 점수 `-inf`
  4. 점수 내림차순으로 정렬. **동점과 `-inf`끼리는 입력 순서(= 인기순)를 유지**하는 안정 정렬. 전략 `als`
- 후보가 0개면 Redis를 읽지 않고 `{"strategy": "popularity", "modelRunId": null, "rankedIds": []}`
- 이미 접촉한 음식점을 제외하지 않는다 (결정 사항)
- Redis 연결 실패/타임아웃은 `503 RECOMMEND_UNAVAILABLE`. place는 이것을 장애로 보고 자체 인기순으로 대체한다 (콜드 스타트처럼 200으로 숨기지 않는다: 장애가 place 로그와 지표에 드러나야 한다)
- 벡터 길이가 맞지 않는 등 예상하지 못한 예외는 `500 RECOMMEND_INTERNAL_ERROR` (원인은 로그만)

응답 `200`:
```json
{ "code": 200, "result": { "strategy": "als", "modelRunId": 12, "rankedIds": [205, 101, 330] } }
```
- `rankedIds`는 `candidateIds`의 순열이다 (같은 원소, 같은 개수). 자르지 않는다: 몇 개를 보여줄지는 place가 정한다
- `strategy`: `als` | `popularity`. `modelRunId`: `als`일 때 사용한 `run_id`, `popularity`이면 `null`
- 점수는 내려주지 않는다 (결정 사항)

| 상태 | errorCode | 조건 |
|---|---|---|
| 400 | `RECOMMEND_INVALID_USER_ID` | `X-User-Id` 누락, 정수 아님, 0 이하 |
| 400 | `RECOMMEND_INVALID_CANDIDATES` | 본문 형식 오류, `candidateIds` 누락, 5000개 초과, 0 이하 원소, 중복 |
| 404 / 405 | `RECOMMEND_NOT_FOUND` / `RECOMMEND_METHOD_NOT_ALLOWED` | 공통 |
| 503 | `RECOMMEND_UNAVAILABLE` | Redis 연결 실패/타임아웃 |
| 500 | `RECOMMEND_INTERNAL_ERROR` | 예상하지 못한 예외 |

### `/health/live`, `/health/ready`
- `live`: 항상 `{"status":"ok"}`
- `ready`: Redis `PING` 성공이면 `200 {"status":"ok"}`, 실패면 `503 {"status":"unavailable"}`. **모델(`current`) 유무는 보지 않는다**: 학습 전에도 인기순으로 정상 응답할 수 있기 때문

### 벡터 읽기 방식
- 요청마다 Redis에서 읽는다 (왕복 3회: `GET`, `HGET`, `HMGET`). 학습 스펙의 "읽기 계약" 그대로
- 기동 시 메모리 적재는 하지 않는다 (결정 사항). 7일차 부하 테스트에서 p95가 문제 되면 그때 `current` 기준 캐시를 검토한다

### rc Alembic 도입
- 의존성 추가: `alembic`, `sqlalchemy`(동기). 드라이버는 이미 있는 `psycopg` (`postgresql+psycopg://`). asyncpg는 쓰지 않는다 (rc에는 async DB 코드가 없다)
- `alembic.ini`, `migrations/env.py`(동기 엔진, `target_metadata=None`), URL은 기존 `resolve_db_url()`(`RC_DB_URL` 또는 `POSTGRES_*`)을 재사용하고 드라이버 접두사만 붙인다
- 리비전 `0001_create_rc_tables`: `interaction`(컬럼·인덱스는 현재 `data/sim_users/schema.sql`과 동일), `model_run`(현재 rc `schema.sql`과 동일)을 **`IF NOT EXISTS`로** 만든다. 이미 3일차 데이터가 있는 개발 DB에서도 `alembic upgrade head`가 그대로 통과하게 하기 위함 (`stamp` 수동 절차 불필요)
- DDL 원문은 `migrations/sql/0001_create_rc_tables.sql` 한 파일에 두고 리비전이 `op.execute`로 실행한다. data 통합 테스트가 같은 파일을 읽어 스키마를 만든다 (place Flyway SQL을 읽는 기존 방식과 같음)
- 이관 후 정리: rc `adapter/outbound/persistence/schema.sql`과 `apply_schema()` 호출 삭제. 학습/평가 배치는 테이블이 없으면 "`alembic upgrade head` 먼저" 안내 오류로 종료. `data/sim_users/schema.sql`에서 `public.interaction` 부분 삭제 (`sim.*`는 그대로 data 소유)
- 다운그레이드는 구현하지 않는다 (`downgrade()`는 `NotImplementedError`). 첫 리비전을 되돌리면 학습 데이터가 사라지므로

## API
[contracts/openapi/recommend-internal.yml](../../contracts/openapi/recommend-internal.yml)이 정본. 구현 전에 계약을 먼저 커밋한다 (`git.md`).

## 인수 조건
### 단위 (Redis/DB 불필요)
- [ ] Given 후보 `[10, 20, 30]`과 점수 `[1.0, 3.0, 2.0]` When 정렬하면 Then `[20, 30, 10]`이다
- [ ] Given 후보 `[30, 10, 20]`과 같은 점수 When 정렬하면 Then 입력 순서 `[30, 10, 20]`이 유지된다 (id 순이 아님)
- [ ] Given 벡터가 없는 후보(점수 `-inf`) 둘이 섞여 있을 때 When 정렬하면 Then 둘은 맨 아래에 입력 순서대로 있다
- [ ] Given 유저 벡터와 음식점 벡터 행렬 When 점수를 계산하면 Then 각 점수가 내적과 같다 (float32 디코딩 포함)
- [ ] Given `current` 없음 fake When 랭킹 서비스를 실행하면 Then 전략 `popularity`, `modelRunId=None`, 입력 순서 그대로이고 유저/음식점 벡터 읽기가 호출되지 않는다
- [ ] Given `current=7`이고 유저 벡터 없음 fake Then 전략 `popularity`, 입력 순서 그대로이고 음식점 벡터 읽기가 호출되지 않는다
- [ ] Given `current=7`, 유저 벡터 있음 fake Then 전략 `als`, `modelRunId=7`, 결과가 입력의 순열이다
- [ ] Given 빈 후보 Then 전략 `popularity`, 빈 결과이고 벡터 저장소가 전혀 호출되지 않는다
- [ ] Given 벡터 저장소가 연결 오류를 던지는 fake Then 서비스가 "추천 불가" 오류를 낸다 (웹에서 503으로 매핑)
- [ ] Given `domain`과 `application` 모듈 Then `fastapi`, `redis`, `implicit`, `psycopg`를 import하지 않는다

### 웹 슬라이스 (FastAPI TestClient, 서비스 fake)
- [ ] Given 정상 요청 Then `200`, 본문 `code == 200`, `result`에 `strategy`/`modelRunId`/`rankedIds`
- [ ] Given `X-User-Id` 누락, `abc`, `0`, `-1` 각각 Then `400 RECOMMEND_INVALID_USER_ID`
- [ ] Given `candidateIds` 누락, 문자열 원소, `0` 원소, 중복, 5001개 각각 Then `400 RECOMMEND_INVALID_CANDIDATES`. 5000개는 `200` (2026-12-11 1000 → 5000)
- [ ] Given 서비스가 추천 불가 오류 Then `503 RECOMMEND_UNAVAILABLE`
- [ ] Given 서비스가 예상하지 못한 예외 Then `500 RECOMMEND_INTERNAL_ERROR`이고 본문에 예외 메시지/스택이 없다
- [ ] Given 없는 경로, `GET /internal/v1/rank` Then 404/405가 공통 형식
- [ ] Given 모든 응답(헬스 제외) Then 본문 `code`가 HTTP 상태와 같다
- [ ] Given `X-Request-Id: abc` Then 응답 헤더에 `abc`, 없으면 UUID가 생성된다
- [ ] Given Redis `PING` 성공/실패 fake Then `/health/ready`가 200/503, `/health/live`는 항상 200 (래퍼 없음)

### 통합 (Testcontainers)
- [ ] (Redis) Given 학습 배치의 `RedisVectorStore.write_version`으로 버전 3을 쓰고 `current=3` When 벡터 읽기 어댑터로 유저 1건과 음식점 여러 건(없는 ID 포함)을 읽으면 Then 쓴 값과 같고 없는 ID는 "없음"이며 결과 순서가 요청 ID 순서와 같다 (쓰기/읽기 키 계약 왕복)
- [ ] (Redis) Given 위 상태 When 앱을 띄워 `POST /internal/v1/rank`하면 Then 내적 순 `als` 응답이고, `current`를 지운 뒤에는 `popularity`다
- [ ] (Postgres) Given 빈 `rc` DB When `alembic upgrade head`를 두 번 실행하면 Then `interaction`, `model_run`과 인덱스 2개가 있고 두 번째도 오류가 없다
- [ ] (Postgres) Given `interaction`과 `model_run`이 이미 `schema.sql`로 만들어져 행이 있는 DB When `alembic upgrade head` Then 성공하고 행이 그대로다
- [ ] (data) Given data 통합 테스트 픽스처가 `migrations/sql/0001_create_rc_tables.sql`로 스키마를 만들 때 Then 기존 sim_users 적재 테스트가 모두 통과한다

## 구현 범위 (헥사고날)
| 계층 | 구성 |
|---|---|
| domain | `rank_stable(candidates, scores)` (안정 정렬, `-inf` 맨 아래), 기존 `decode_vector` 재사용. 기존 `ranking.rank`(동점 id 순)는 평가 전용으로 그대로 둔다 |
| application | port in `RankCandidatesUseCase`, port out `VectorReader`(`current_run_id`, `user_vector(run, uid)`, `item_vectors(run, ids)`), 서비스 `RankCandidatesService`, 결과 모델 `RankResult(strategy, model_run_id, ranked_ids)` |
| adapter in | `web/rank_router.py`, `web/health_router.py`, `web/errors.py`, `web/request_id.py` |
| adapter out | `cache/redis_store.py`의 `RedisVectorStore`에 읽기 메서드 추가 (`VectorReader` 구현. 키 상수를 쓰기와 공유) |
| core | 설정(`REDIS_URL`) |
| 마이그레이션 | `alembic.ini`, `migrations/env.py`, `migrations/versions/0001_*.py`, `migrations/sql/0001_create_rc_tables.sql` |

테스트 순서: `rank_stable` → `RankCandidatesService`(fake `VectorReader`) → 라우터 슬라이스 → Redis 통합 → Alembic 통합.

## 비범위
- place 쪽 호출/폴백 (place-recommend), Dockerfile/compose (infra-compose-fullstack)
- 이미 본 음식점 제외, 다양성/거리 보정, 업종 필터
- 기동 시 벡터 메모리 적재와 캐시, 모델 버전 핫스왑 알림
- 이벤트 소비와 유저 벡터 증분 갱신(6일차), JWT 검증(5일차, 게이트웨이)
- 유저 인증: `X-User-Id`를 그대로 신뢰한다 (내부 API, 게이트웨이 비노출)

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 콜드 스타트와 학습 전은 **입력 순서 그대로**(`popularity`) 반환, 인기순 계산은 place가 한다 | 인기순 정의가 place 한 곳에만 있어 "신규 유저"와 "recommend 장애"의 결과가 같다. recommend는 `restaurant_stat`을 모르고 다른 DB를 읽지 않는다 | recommend가 자체 인기순(학습 쌍 접촉 유저 수)을 Redis에 올려 사용: 정의가 둘로 갈리고 장애 시 결과가 달라짐. 학습 배치 변경도 필요 |
| 동점/벡터 없는 음식점은 입력 순서 유지 | 입력이 인기순이므로 "모르는 음식점은 인기순으로 뒤에"가 자연스럽다 | 평가와 같은 id 오름차순(인기와 무관한 순서) |
| 콜드 스타트 기준 = 유저 벡터 없음 | rc API가 DB를 읽지 않고 Redis만 본다. 학습된 유저는 이력이 최소 1쌍 | 기획서의 "N건 미만" 임계값(근거 없는 N, `interaction` 조회 필요) |
| Redis 장애는 503, 콜드 스타트는 200 | 장애는 place의 폴백 경로로 드러나야 한다. 콜드 스타트는 정상 동작 | 장애도 200 `popularity`로 숨김(장애 감지 불가) |
| 요청마다 Redis에서 읽기 | 포인터 `SET` 한 번으로 즉시 모델 전환되고 갱신 경로가 따로 필요 없다. 후보 ≤ 5000이라 `HMGET` 1회 (2026-12-11 1000 → 5000) | 기동 시 전량 메모리 적재(빠르지만 전환 감지/재적재 필요, 6일차 증분 갱신과 충돌) |
| `rankedIds`는 자르지 않은 전체 순열 | 계약이 단순하고 place가 슬라이스한다. 5000개 ID라도 수십 KB | `limit` 파라미터(계약 필드 증가, 이득 작음) |
| 점수 미노출, `strategy`/`modelRunId`만 | 점수는 모델마다 스케일이 달라 소비자가 쓸 데가 없다. 전략/버전은 디버깅과 7일차 수치에 필요 | 점수 포함 |
| 이미 접촉한 음식점 제외 안 함 | 지도에서 단골집이 사라지면 오히려 어색하다. 제외하려면 `interaction` 조회가 필요해 API가 DB에 의존 | 평가처럼 제외(평가 스펙은 "제품 결정은 4일차에 다시"로 남김) |
| `X-User-Id`는 헤더 | `api.md`의 유저 식별 규약. place가 받은 헤더를 그대로 전달 | 본문 `userId` |
| Alembic 리비전이 `IF NOT EXISTS` SQL 파일 실행 | 3일차 데이터가 있는 DB에서 `stamp` 없이 그대로 올라간다. data 테스트가 같은 SQL을 재사용 | 일반 `op.create_table`(기존 DB는 수동 `stamp` 필요), data가 rc `alembic`을 subprocess로 실행 |
| 동기 SQLAlchemy + psycopg | rc는 이미 psycopg 동기. API는 DB를 안 쓰므로 async가 필요 없다 | auth처럼 asyncpg(드라이버 추가) |

## 승인 질문 (4일차 스펙 3개 공통 번호)
> 2026-11-12 사용자 승인: 1~5 모두 아래 추천안대로.
1. **`restaurant_stat`이 비어 있음**: 합성 이벤트는 rc에만 있어 place 인기순이 사실상 `id` 순이다. 추천: 4일차 범위에 넣지 않고 그대로 둔다 (폴백 동작 자체는 검증됨). 데모 품질이 필요하면 별도 data 스펙(합성 REVIEW → `place.restaurant_stat` 집계, data는 이미 place에 씀)을 추가한다
2. **서킷 브레이커**: 기획서 5절은 "서킷 브레이커"를 적지만 4일차 완료 기준은 타임아웃 폴백으로 충족된다. 추천: 이번에는 타임아웃 + 폴백만, Resilience4j는 7일차 부하 테스트에서 효과를 측정할 때 도입 (Spring Boot 4.1 호환도 그때 확인)
3. **place `/health/*` 없음**: `api.md` 규약 미준수. 추천: 이번 범위 밖, 별도 작은 스펙으로 (compose healthcheck는 그 뒤에 추가)
4. **`api.md`의 계약 경로 `/internal/rank`**: `/internal/v1/rank`로 고칠지. 추천: 고친다 (기획서 8절, 경로 규칙과 일치)
5. **rc Alembic 이관에 따른 기존 스펙 문장 갱신**: 학습/평가/data-sim-load 스펙의 "`schema.sql` 임시" 문장과 CLAUDE.md 10번의 rc 문구. 추천: 구현 PR에서 팀장이 함께 고친다

## 확신이 약한 부분
- Redis 소켓 타임아웃 100ms: 로컬 기준 추정값. place 타임아웃(300ms)보다 충분히 작아야 503이 place 타임아웃보다 먼저 난다
- 1만 유저/1.2만 음식점, 후보 500개 기준 rank 처리 시간은 수 ms로 예상하지만 측정 전이다
- `RECOMMEND_` 접두사: 규약은 `<서비스>_`인데 서비스명이 문서상 recommend, 폴더/스코프는 rc라 둘 다 가능하다. 문서 서비스명을 따랐다
