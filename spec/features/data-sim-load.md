# 합성 페르소나/이벤트 적재 CLI

- 서비스: data (`data/`)
- 관련 일차: 2일차 마지막 단계 (생성기 → `rc` DB 적재)
- 상태: 승인됨 (구현 완료, 승인 항목 1~4 모두 추천안대로 승인)
- 선행: [data-synthetic-users.md](data-synthetic-users.md) (`Persona`), [data-synthetic-events.md](data-synthetic-events.md) (`generate_interactions`), [data-synthetic-restaurants.md](data-synthetic-restaurants.md) (적재 패턴)

## 목적
합성 페르소나를 `rc.sim.persona`에, 합성 이벤트를 `rc.public.interaction`에 재현 가능하고 멱등하게 적재해서 3일차 ALS 학습과 취향 복원 평가의 입력을 DB에 만든다. 또한 합성 데이터를 **나중에 한 번에 정리**(`--purge`)할 수 있어야 한다.

**합성 유저 명부 원칙**: 어떤 `user_id`가 합성인지는 `user_id >= 1,000,000` 같은 번호 관례가 아니라 `sim.persona`에 있는지로 판단한다. 재적재와 정리는 모두 이 명부 기준으로만 `interaction`을 건드린다.

## 문서와의 충돌 (먼저 읽을 것)
이벤트 생성에는 `place.restaurant`의 `id`, `category_code`, 좌표가 필요하다 (`RestaurantRef`). 그런데 [CLAUDE.md](../../CLAUDE.md) 구조 메모와 [db-design.md](../plan/db-design.md) 원칙은 "다른 서비스 DB를 직접 조회하지 않는다"이다. 해결안은 아래 "결정 사항"의 **음식점 입력 경로**에 있다. 이 스펙은 추천안(A)을 전제로 쓰였고, A가 거부되면 `동작`의 "음식점 입력" 항목과 인수 조건 중 `source` 관련 항목만 바뀐다.

참고: `data/`는 이미 `place` DB에 직접 쓴다 (`seed_restaurants`, `semas`). 즉 현재 규칙은 서비스 런타임 간 금지로 읽히고, `data/` 오프라인 도구는 문서상 예외가 정리되어 있지 않다. 이 정리가 승인 질문 1번이다.

## 동작
- 적재: `uv run python -m sim_users --users 10000 --seed 42 --end 2026-10-01`
- 정리: `uv run python -m sim_users --purge` (적재 인자와 함께 쓸 수 없다)
  - 인자: `--users`(기본 10000), `--seed`(기본 42), `--start-id`(기본 1,000,000), `--mean-events`(기본 30), `--days`(기본 180), `--end`(필수, ISO 날짜 또는 시각. tz가 없으면 UTC로 간주)
  - `--end`를 필수로 두는 이유: 기본값을 현재 시각으로 하면 같은 인자라도 날마다 결과가 달라진다 (재현성)
- 흐름
  1. **음식점 입력**: `PLACE_DB_URL`로 연결해 활성 음식점의 `id, category_code, lng, lat`을 읽기 전용으로 가져온다 (`SELECT ... WHERE is_active ORDER BY id`, 좌표는 `ST_X(geom)`, `ST_Y(geom)`). `RestaurantRef`로 변환한다. `category_code`가 `CATEGORY_CODES`에 없는 행은 건너뛰고 건수를 보고한다
  2. 활성 음식점이 0건이면 아무것도 쓰지 않고 오류 메시지와 함께 종료한다 (기존 데이터를 지우지 않음)
  3. **생성**: `generate_personas(users, seed, start_id)` → `generate_interactions(personas, refs, seed + 1, mean_events=..., end=..., days=...)`. 두 생성기가 같은 난수열을 공유하지 않도록 이벤트 시드는 `seed + 1`로 고정한다
  4. **적재**: `RC_DB_URL`(없으면 `POSTGRES_*`로 `rc` DB)로 연결해 한 트랜잭션에서 아래 순서로 수행한다. 중간에 실패하면 전부 롤백된다
     1. 스키마 보장 (`schema.sql`)
     2. **충돌 검사**: 이번에 만들 `user_id` 중 `interaction`에 이미 행이 있는데 `sim.persona`에는 없는 것이 있으면(합성이 아닌 데이터와 ID 충돌) 아무것도 쓰지 않고 충돌 ID 일부를 보여주며 오류로 종료한다
     3. 명부(`sim.persona`)에 있는 모든 유저의 `interaction` 삭제 → `sim.persona` 비움 → 새 페르소나 삽입 → 새 이벤트 `COPY`, 그리고 `sim.restaurant_ref`를 비우고 이번 음식점 목록으로 채움 (같은 트랜잭션이라 순서는 결과에 영향 없음). 즉 **명부 전체를 이번 실행 결과로 교체**한다 (유저 수를 줄여 다시 돌려도 이전 실행의 잔여 데이터가 남지 않는다)
  5. 결과 출력: 페르소나 건수, 활성 음식점 수(건너뜀 포함), 이벤트 종류별 건수, 교체로 지운 이벤트 건수
- **정리(`--purge`)**: `RC_DB_URL`로 연결해 한 트랜잭션에서 (1) `DELETE FROM interaction WHERE user_id IN (SELECT user_id FROM sim.persona)` (2) `DROP SCHEMA sim CASCADE`를 수행한다. `place` DB는 읽지도 쓰지도 않는다. `sim` 스키마가 없으면 아무것도 하지 않고 "정리할 합성 데이터 없음"을 출력하고 성공 종료한다 (멱등). 지운 이벤트 건수와 페르소나 건수를 출력한다. `public.interaction` 테이블 자체는 rc 서비스 소유(임시 DDL)이므로 지우지 않는다
- 같은 인자와 같은 `place` 음식점 집합이면 `rc` 결과가 항상 같다 (재적재는 명부 전체 교체이므로 몇 번 실행해도 같다). 음식점 집합이 바뀌면(적재 추가, 폐업) 이벤트도 달라지는 것이 정상이다
- 연결 정보는 환경변수: `PLACE_DB_URL`(기존), `RC_DB_URL`(JDBC 형식 허용, `?` 이후 제거) 또는 `POSTGRES_*`. 기본은 compose의 `place` / `rc` DB. 기존 `connection_url()`을 DB 이름과 변수명을 받도록 일반화하되 `seed_restaurants` 동작은 변하지 않는다

### 스키마 (db-design 범위 안, 마이그레이션 도구 도입 없음)
`data/sim_users/schema.sql`을 CLI가 시작할 때 실행한다. 모두 `IF NOT EXISTS`라 여러 번 실행해도 안전하다.

| 테이블 | 컬럼 | 비고 |
|---|---|---|
| `sim.persona` | `user_id` bigint PK, `category_pref` jsonb NOT NULL, `price_tier` smallint NOT NULL, `home_lng`, `home_lat`, `work_lng`, `work_lat` double precision NOT NULL, `distance_sensitivity` double precision NOT NULL | `rc`에는 PostGIS가 없어서([db-design](../plan/db-design.md) "PostGIS는 place에만") 좌표를 숫자 컬럼으로 둔다. `category_pref`는 `{"KOREAN": 0.31, ...}` 형태 (업종 순서 의존 제거) |
| `sim.restaurant_ref` | `restaurant_id` bigint PK, `category_code` varchar NOT NULL, `lng`, `lat` double precision NOT NULL | 이벤트 생성에 쓴 음식점 스냅샷. recommend 오프라인 평가가 `place`를 읽지 않고 쓰도록 복사해 둔다 (2026-11-09 추가, [recommend-offline-evaluation](recommend-offline-evaluation.md)) |
| `public.interaction` | db-design 정의 그대로: `id` bigint identity PK, `user_id`, `restaurant_id`, `event_type`, `rating` smallint NULL, `occurred_at` timestamptz | 인덱스 `(user_id, occurred_at)`, `(occurred_at)`. 유니크 제약은 추가하지 않는다 (아래 결정 참고) |

- `interaction`의 DDL 정본은 원래 rc 서비스의 마이그레이션이다. rc에 아직 마이그레이션이 없어서 `schema.sql`이 **임시로** 같은 정의를 만든다. rc 첫 마이그레이션이 생기면 `interaction` 부분은 `schema.sql`에서 지우고, data 통합 테스트는 place와 같은 방식(서비스 마이그레이션 적용)으로 바꾼다. **4일차(2026-11-12) 이관 완료**: `interaction` DDL 정본은 `seoul_restaurant_recsys_rc/migrations/sql/0001_create_rc_tables.sql`이고, data `schema.sql`에는 `sim.*`만 남았으며 data 통합 테스트가 그 SQL 파일을 읽는다
- `sim.persona`는 서비스가 아니라 평가용이므로 `schema.sql`이 정본이다

### 적재 규칙
- **페르소나**: 명부 전체 교체 (삭제 후 삽입). 같은 입력을 다시 적재해도 건수가 늘지 않고, 값이 바뀌었으면 바뀐 값이 들어간다
- **이벤트**: 삭제 대상은 오직 명부에 있는 유저의 `interaction`이다 (같은 트랜잭션, 삽입은 `COPY`). 명부에 없는 `user_id`(실유저)는 번호와 무관하게 건드리지 않는다
- `rating`은 생성기가 `REVIEW`일 때만 값을 주고 그 외는 `NULL`이다. 적재는 그대로 옮긴다
- `restaurant_stat` 재집계, `auth.users` 등록은 하지 않는다 (비범위)
- 합성 음식점은 `place.restaurant.source = 'synthetic'`로 이미 구분되어 있고, 이 도구는 `place`를 쓰지 않는다. 합성 음식점 정리는 별도 (아래 비범위)

## API
없음 (CLI). `contracts/` 변경 없음.

## 인수 조건
단위 테스트(DB 불필요)가 대부분이고, DB 통합 테스트는 6개만 둔다.

### 단위
- [ ] Given 인자 없이 `--end`만 줄 때 When 파싱하면 Then `users=10000, seed=42, start_id=1_000_000, mean_events=30, days=180`이다
- [ ] Given `--end`가 없을 때 When 파싱하면 Then 종료 코드 2로 실패한다
- [ ] Given `--end 2026-10-01` (tz 없음) When 파싱하면 Then 2026-10-01 00:00 UTC의 tz-aware datetime이다
- [ ] Given `--users 0`, `--mean-events 0`, `--days 0` 각각 When 파싱하면 Then 종료 코드 2로 실패한다
- [ ] Given `--purge`만 줄 때 When 파싱하면 Then 성공하고 `--end`를 요구하지 않는다
- [ ] Given `--purge`와 `--users`(또는 `--end` 등 적재 인자) 함께 When 파싱하면 Then 종료 코드 2로 실패한다
- [ ] Given `Persona` When 행으로 변환하면 Then `home/work`가 lng/lat 컬럼으로 풀리고 `category_pref`는 모든 `CATEGORY_CODES`를 키로 가진 JSON이다
- [ ] Given 같은 `Persona` When 두 번 행으로 변환하면 Then 직렬화 결과가 바이트까지 같다 (키 순서 고정)
- [ ] Given `Interaction` (REVIEW, rating 4 / CLICK, rating None) When 행으로 변환하면 Then 컬럼 순서가 `(user_id, restaurant_id, event_type, rating, occurred_at)`이고 `rating=None`은 `NULL`이다
- [ ] Given 음식점 행들 When `RestaurantRef`로 변환하면 Then 좌표는 (lng, lat) 순서이고, `CATEGORY_CODES`에 없는 업종은 제외되며 제외 건수가 반환된다
- [ ] Given 같은 인자와 같은 음식점 목록 When 데이터셋을 두 번 만들면 Then 페르소나와 이벤트가 완전히 같다
- [ ] Given 데이터셋 생성 When 이벤트를 만들면 Then 이벤트 시드는 `seed + 1`이다 (페르소나와 난수열 분리)
- [ ] Given 활성 음식점 0건 When 실행하면 Then 쓰기 없이 오류로 종료한다 (fake 연결로 INSERT/DELETE가 호출되지 않음을 확인)
- [ ] Given `RC_DB_URL=jdbc:postgresql://h:5432/rc?x=y` When URL을 만들면 Then `postgresql://h:5432/rc`이다. 없으면 `POSTGRES_*`와 DB 이름 `rc`로 만든다
- [ ] Given 기존 `PLACE_DB_URL` 규칙 When 일반화 후에도 Then 기존 `test_connection_url`이 그대로 통과한다
- [ ] Given 음식점 조회 SQL Then `SELECT`로 시작하고 `is_active`와 `ORDER BY id`를 포함하며 `INSERT/UPDATE/DELETE`를 포함하지 않는다
- [ ] Given 정리 SQL Then `interaction` 삭제는 `sim.persona`의 `user_id` 서브쿼리 조건을 포함하고 `user_id` 숫자 범위 비교(`>=`, `BETWEEN`)를 쓰지 않으며, 마지막에 `DROP SCHEMA sim CASCADE`가 있다
- [ ] Given 정리 모드 When 실행하면 Then `place` DB 연결을 만들지 않는다 (fake로 호출 여부 확인)

### DB 통합 (Testcontainers, PostGIS 컨테이너 하나에 `rc` DB를 추가로 만들어 사용)
- [ ] Given 빈 `rc` DB When `schema.sql`을 두 번 적용하고 페르소나를 두 번 적재하면 Then 오류 없이 `sim.persona` 건수가 늘지 않고, 값을 바꿔 다시 적재하면 바뀐 값이 들어간다 (`category_pref` jsonb 왕복 포함)
- [ ] Given 명부에 없는 `user_id`의 이벤트(`5`와, 번호는 1,000,000 이상이지만 명부에 없는 것)가 이미 있을 때 When 같은 인자로 두 번 적재하면 Then 명부 유저의 이벤트 건수는 늘지 않고 명부에 없는 행은 두 번 모두 그대로이며 `rating` 규칙(`REVIEW`만 값)이 DB에서도 유지된다
- [ ] Given 먼저 `--users` 100으로 적재한 뒤 When `--users` 50으로 다시 적재하면 Then 페르소나는 50건이고 이전 실행의 나머지 50명의 이벤트는 남지 않는다
- [ ] Given 만들 `user_id`와 같은 ID의 이벤트가 `interaction`에 있고 명부에는 없을 때 When 적재하면 Then 오류로 종료하고 `interaction`/`sim.persona`가 전혀 바뀌지 않는다 (롤백)
- [ ] Given 합성 적재와 명부 밖 이벤트가 섞여 있을 때 When `--purge`하면 Then 명부 유저의 이벤트만 사라지고 명부 밖 행은 남으며 `sim` 스키마가 없어진다. 한 번 더 `--purge`해도 오류 없이 성공한다
- [ ] Given place 스키마에 활성/비활성 음식점이 있을 때 When 음식점을 읽으면 Then 활성만 `id` 순서로 `(id, category_code, lng, lat)`을 반환하고, 같은 연결에서 쓰기를 시도하면 읽기 전용 오류가 난다

### 종단 확인 (수동, 자동 테스트 아님)
- [ ] Given place에 음식점이 적재된 개발 DB When `--users 10000`으로 실행하면 Then `sim.persona` 10,000건, `interaction`에 `CLICK ≥ VISIT ≥ REVIEW`이고 세 종류 모두 존재하며, 같은 명령을 다시 실행해도 건수가 같다
- [ ] Given 위 상태 When `--purge`하면 Then `interaction`이 0건이 되고 `sim` 스키마가 없으며, `place.restaurant`는 그대로다

## 구현 범위
- `data/sim_users/`에 추가: `__main__.py`(인자 파싱·조립), `source.py`(place 읽기 전용 조회 함수 하나), `loader.py`(rc 쓰기: 스키마, 충돌 검사, 명부 교체 적재, 정리), `schema.sql`
- 행 변환과 데이터셋 조립은 DB 없는 순수 함수로 두고 `generator`/`events`는 `psycopg`를 import하지 않는 규칙을 유지한다
- 새 의존성 없음 (`psycopg[binary]`, `testcontainers`는 이미 있음). 마이그레이션 도구는 도입하지 않는다

## 비범위
- `auth.users`에 합성 유저 등록 (`is_synthetic = true`): auth DB 접근과 로그인 불가 계정 정책이 얽혀 별도 스펙
- 합성 음식점(`place.restaurant.source = 'synthetic'`)과 `restaurant_stat`의 정리: place 소유 데이터라 `--purge` 범위가 아니다. 필요하면 place 쪽에서 `source` 기준으로 별도 스펙
- `--purge`의 확인 프롬프트, `--dry-run` (명부 기준 삭제라 범위가 좁고 `rc`의 합성 전용 데이터만 대상이다)
- `restaurant_stat` 재집계, place `review` 적재, 이벤트 스트리밍
- 100만 유저 규모 최적화, `interaction` 파티셔닝
- rc 마이그레이션(Alembic) 도입, DB 접근 규칙 문구 수정 (승인 후 팀장이 처리)

## 결정 사항 (승인 필요)

### 음식점 입력 경로 (규칙 충돌 해결)
| 안 | 내용 | 평가 |
|---|---|---|
| **A. `place` DB 읽기 전용 조회 (추천)** | `data/`의 오프라인 도구가 `PLACE_DB_URL`로 `SELECT` 한 문장만 실행. 읽기 전용 트랜잭션, 컬럼 4개, 함수 하나(`source.py`)로 격리. CLAUDE.md/db-design에 "data/ 오프라인 도구의 읽기 전용 조회는 예외"를 한 줄 명시 | 가장 단순하고 14만 건도 수 초. 규칙의 문구와는 어긋나므로 예외 승인이 필요. `data/`가 이미 `place`에 쓰고 있어 신규 위험이 작음. 나중에 B/C로 바꿔도 `source.py`만 교체 |
| B. `place` 공개 API 순회 | `GET /api/v1/places?bbox`를 격자로 쪼개 반복 호출 | 규칙 준수. 그러나 `limit` 최대 200, 커서 없음, 정렬이 인기순이라 14만 건을 빠짐없이 얻는 것을 보장할 수 없음. place가 떠 있어야 함 |
| C. `place` 내부 export 엔드포인트 | `/internal/v1/restaurants/export`(id, category, lng, lat 스트리밍)를 `contracts/`에 먼저 추가하고 place가 구현 | 규칙과 소유권에 가장 맞음. 계약 변경 + Kotlin 구현 + 테스트가 필요해 2일차 범위를 넘고, 일회성 시드 도구 하나 때문에 내부 API를 늘리게 됨. 서비스가 이 데이터를 런타임에 쓰게 되면 그때 도입 |

### 그 외
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 스키마는 `data/sim_users/schema.sql`의 `IF NOT EXISTS` DDL을 CLI가 실행 | 마이그레이션 도구를 도입하지 않고 db-design 정의 그대로 만든다. `sim.persona`는 평가용이라 정본이 data, `interaction`은 rc 첫 마이그레이션 때 정본을 넘기고 임시 복제를 지운다 | rc에 Alembic을 지금 도입 (요청 범위 밖), 사용자가 수동으로 DDL 실행 (재현성 약함) |
| `interaction`에 유니크 제약을 추가하지 않고 "명부 기준 삭제 후 `COPY`"로 멱등 | db-design의 `interaction` 정의를 바꾸지 않는다. 실서비스 이벤트는 같은 클릭이 반복될 수 있어 `(user, restaurant, event_type)` 유니크가 맞지 않음. 삭제 대상은 명부(`sim.persona`)에 있는 유저로 한정되어 실이벤트와 섞이지 않는다 | `(user_id, restaurant_id, event_type)` 유니크 + `ON CONFLICT DO NOTHING` (db-design 수정 필요, 실이벤트와 충돌 가능), 전체 truncate (실이벤트 파괴) |
| **합성 유저 명부 = `sim.persona`**, 재적재는 명부 전체 교체, 정리는 명부 기준 삭제 + `sim` 스키마 DROP | `user_id >= 1,000,000`은 관례일 뿐 실유저 ID와 겹치면 지울 수 없는 근거가 약하다. 명부 기준이면 번호와 무관하게 정확히 합성분만 건드리고, 유저 수를 줄여 재적재해도 잔여가 없으며, `--purge`가 `sim` 통째 DROP으로 평가용 흔적까지 한 번에 지운다 | 번호 범위로 삭제(실유저 ID 충돌 시 오삭제), `interaction`에 `is_synthetic` 컬럼 추가(db-design 변경, 실서비스 테이블에 합성 개념 침투), 페르소나 upsert + 범위 삭제 |
| 명부에 없는데 `interaction`에 이미 있는 ID와 충돌하면 중단 | 명부 기준 삭제는 명부 밖 행을 지키는 대신, 같은 ID로 합성 이벤트를 섞어 넣으면 실데이터를 오염시킨다 | 충돌 무시하고 삽입, 충돌 행 삭제 |
| 좌표를 `home_lng/home_lat/work_lng/work_lat` 숫자 컬럼으로 저장 | `rc`에 PostGIS를 설치하지 않는다는 db-design 원칙. 평가에서는 숫자만 있으면 충분 | `rc`에 PostGIS 설치, 좌표를 jsonb로 저장 |
| `category_pref`는 jsonb 한 컬럼 | 업종이 `ASIAN`처럼 늘어도 스키마 변경이 없고, 평가 코드가 키로 접근 | 업종별 컬럼 11개, 별도 long 테이블 |
| `--end` 필수, 이벤트 시드 `seed + 1` | 시각 비의존으로 재현성 확보, 난수열 상관 방지 | `--end` 기본값 현재 시각, 같은 시드 공유 |
| 페르소나·이벤트 적재를 한 트랜잭션 | 페르소나만 있고 이벤트가 없는 중간 상태를 남기지 않음 | 단계별 커밋 |
| 통합 테스트 6개만 | 단위로 검증 가능한 것(변환, 조립, 인자, SQL 문구)은 DB 없이 처리. DB가 필요한 것은 DDL 멱등, 명부 기준 재적재/축소/충돌 롤백, 정리, 읽기 전용 조회뿐 | 단계마다 Testcontainers 테스트 |

## 정합성 메모
- 승인에 따라 [CLAUDE.md](../../CLAUDE.md)와 [db-design.md](../plan/db-design.md)에 `data/` 읽기 전용 예외를 한 줄씩 추가했고, db-design의 `sim` 절을 이 스펙의 `sim.persona` 정의로 갱신했다
- db-design "미정"은 마이그레이션 도구를 "결정됨(place Flyway, auth/recommend Alembic)"으로 적고 있지만, rc에는 아직 Alembic 의존성과 마이그레이션이 없다. 이 스펙은 도구를 도입하지 않고 `schema.sql`로 우회한다

## 승인 항목 (사용자 승인 완료)
1. `data/` 오프라인 도구의 `place` DB 읽기 전용 조회를 규칙의 예외로 승인 (A안). 승인 시 CLAUDE.md와 db-design에 한 줄 추가
2. `interaction` 임시 DDL을 data가 만드는 방식(`schema.sql`) 승인 (rc 첫 마이그레이션 때 정본 이관)
3. 합성 `user_id`의 `auth.users` 등록은 보류 (이 스펙은 등록하지 않음)
4. 합성 유저 명부(`sim.persona`) 기준 재적재와 `--purge` (위 결정 사항)
