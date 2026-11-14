# ALS 학습 배치와 벡터 저장

- 서비스: recommend (`seoul_restaurant_recsys_rc`)
- 관련 일차: 3일차 (1/2). 평가는 [recommend-offline-evaluation.md](recommend-offline-evaluation.md)
- 상태: 승인됨 (구현 완료 2026-11-09. `model_run`은 rc `schema.sql`로 시작했고, 4일차(2026-11-12)에 rc Alembic 리비전 `0001`로 이관 완료. rc `schema.sql`은 삭제됨. 아래 `schema.sql` 언급은 3일차 당시 기록)
- 선행: [data-sim-load.md](data-sim-load.md) (`rc.public.interaction` 적재)

## 목적
`rc.interaction`의 클릭/방문/리뷰를 `implicit` ALS로 학습해 유저/음식점 벡터를 Redis에 버전째 원자적으로 올리고, 학습 실행 기록을 `rc.model_run`에 남긴다. 4일차 recommend API가 이 벡터를 읽어 후보를 재정렬한다.

## 문서와의 충돌 (먼저 읽을 것)
| 항목 | 기존 문서 | 이 스펙 | 처리 |
|---|---|---|---|
| 마이그레이션 | db-design "미정" 절은 Alembic을 "결정됨"으로 적고, CLAUDE.md 원칙 10은 마이그레이션 도구를 "미정"으로 둔다. rc에는 Alembic도 DB 드라이버도 아직 없다 | `model_run` DDL을 rc의 `schema.sql`(`IF NOT EXISTS`)로 만든다. Alembic은 도입하지 않는다 | 2일차 승인 선례(`data/sim_users/schema.sql`)와 같은 우회. 승인 질문 1번 |
| rc DB 접근 | 기획서 3.1은 Python 공통 스택으로 SQLAlchemy 2.0 async + asyncpg를 적는다 | 배치는 동기 `psycopg`로 SQL을 직접 쓴다 | persistence 규약의 "대량 읽기는 SQL, `psycopg` 허용"에 해당. 새 의존성이라 승인 질문 2번 |
| 분할 단위 | 기획서 7절 "유저별 이벤트 마지막 20%" | 평가 스펙에서 이벤트가 아니라 (유저, 음식점) 쌍 단위로 자른다 | 평가 스펙에서 이유 설명 |

`db-design.md`, 기획서, `contracts/`는 이 스펙이 고치지 않는다. `model_run` 컬럼은 db-design 그대로(`id`, `trained_at`, `params`, `metrics`)이고, 서빙용/평가용 구분은 `params.purpose`에 담는다.

## 동작
- 실행: `uv run python -m app.adapter.inbound.batch train [--factors 64] [--regularization 0.01] [--iterations 15] [--alpha 10] [--seed 42]`
- 연결: `RC_DB_URL`(JDBC 형식 허용, `?` 이후 제거, 없으면 `POSTGRES_*`로 `rc` DB), `REDIS_URL`(기본 `redis://localhost:6379/0`). 둘 다 새 환경변수 이름이다 (`.env.example`에 추가)

### 흐름
1. `interaction` 전체를 읽는다 (`user_id, restaurant_id, event_type, rating, occurred_at`). 0건이면 아무것도 쓰지 않고 오류로 종료한다 (종료 코드 1)
2. **쌍으로 묶는다**: `(user_id, restaurant_id)`마다 어떤 이벤트가 있는지만 본다 (같은 종류가 여러 건이어도 한 번으로 침, 평점은 가장 늦은 REVIEW의 것)
3. **강도 `r`과 신뢰도 `c`**: 아래 "암묵 피드백" 규칙
4. **인덱스**: `user_id`, `restaurant_id`를 각각 오름차순으로 정렬해 0부터 번호를 매긴다 (입력 행 순서와 무관하게 같은 행렬)
5. 희소 행렬 `(유저 × 음식점)`의 값을 `c`로 채워 `FactorTrainer`(implicit ALS)에 넘긴다
6. `model_run`에 한 행을 넣는다 (`trained_at` = 학습 종료 시각, `params` 아래 참고, `metrics` = `NULL`)
7. Redis에 `run_id`로 버전된 키를 쓰고, 개수를 검증한 뒤 포인터를 바꾼다 (아래 "Redis")
8. 결과 출력: `run_id`, 유저/음식점/쌍 수, 학습 소요 시간

### 암묵 피드백 → 신뢰도
쌍의 강도 `r`:

| 쌍의 이벤트 | `r` |
|---|---|
| CLICK만 | 1 |
| CLICK + VISIT | 1 + 3 = 4 |
| VISIT/REVIEW가 있고 REVIEW 평점이 3, 4, 5 | 1 + 3 + 보너스 (평점 3→1, 4→3, 5→5). 즉 5, 7, 9 |
| REVIEW 평점이 1~2 | 1 ("가봤지만 별로"라 방문 가중치를 빼고 CLICK 수준으로 낮춘다) |

- 신뢰도 `c = 1 + alpha · r`, 기본 `alpha = 10` (그래서 `c`는 11~91). 선호 `p`는 이벤트가 있으면 1
- 가중치와 보너스는 도메인 상수 하나로 두고 `params`에 그대로 기록한다
- 이벤트가 VISIT/REVIEW만 있고 CLICK이 없는 쌍(실데이터에서 가능)도 위 표의 합산 규칙을 따른다: CLICK 항은 "쌍이 존재하면 항상 1"로 센다 (최소 강도 1)
- 부정 피드백(싫어함)을 음수로 모델링하지 않는다. implicit ALS는 신뢰도가 양수여야 한다

### 학습 파라미터와 재현성
- 기본값: `factors=64`, `regularization=0.01`, `iterations=15`, `alpha=10`, `seed=42`. 입력 검증: `factors ≥ 1`, `iterations ≥ 1`, `regularization ≥ 0`, `alpha > 0` (아니면 종료 코드 2)
- `implicit.cpu.als.AlternatingLeastSquares(factors, regularization, iterations, random_state=seed, num_threads=1)`. CPU 클래스를 직접 쓰므로 GPU를 쓰지 않는다 (이 클래스에는 `use_gpu` 인자가 없다. 구현 중 확인, 2026-11-09 정정). 단일 스레드로 고정해 같은 입력이 같은 벡터가 되게 한다. BLAS 스레드는 `threadpoolctl.threadpool_limits(1, "blas")`로 학습 구간에서 1로 고정한다
- 같은 `interaction`과 같은 파라미터면 같은 벡터다. 재현은 **같은 머신/같은 라이브러리 버전**에서만 보장하고, 버전은 `params`에 남긴다
- 하이퍼파라미터 튜닝은 이 스펙의 범위가 아니다

### `model_run.params` (jsonb)
```json
{
  "purpose": "serving",
  "factors": 64, "regularization": 0.01, "iterations": 15, "alpha": 10, "seed": 42,
  "weights": {"click": 1, "visit": 3, "review_bonus": {"3": 1, "4": 3, "5": 5}, "low_rating_max": 2},
  "libs": {"implicit": "0.7.3", "numpy": "..."},
  "input": {"events": 0, "pairs": 0, "users": 0, "items": 0, "first_at": "...", "last_at": "..."}
}
```
`metrics`는 서빙 모델에서는 `NULL`이다. 포트폴리오 수치는 평가 실행 행에 들어간다 (평가 스펙).

### Redis (4일차 API가 읽는 형태)
| 키 | 타입 | 내용 |
|---|---|---|
| `rc:model:current` | string | 서빙 중인 `run_id` (십진 문자열). **이 키만 바꾸면 전환된다** |
| `rc:model:{run_id}:users` | hash | field = `user_id`(십진 문자열), value = float32 little-endian 바이트 (`4 × factors` bytes) |
| `rc:model:{run_id}:items` | hash | field = `restaurant_id`, value = 같은 형식 |

- 읽기 계약: `GET rc:model:current` → `HGET rc:model:{id}:users {uid}` 1건 + `HMGET rc:model:{id}:items {rid...}` 후보 수백 건, 점수 = 내적. 왕복 3회 이내이고 후보 ID 순서가 응답 순서와 같다
- 쓰기 순서: ① 두 hash를 새 `run_id`로 쓴다 (파이프라인, 1,000건씩) ② `HLEN`이 유저 수/음식점 수와 같은지 검증 ③ `SET rc:model:current {run_id}` ④ 정리. ③ 전에는 기존 서빙이 전혀 바뀌지 않는다
- 정리: `rc:model:*:users` 키를 `SCAN`해서 `run_id`를 모으고, **새 `run_id`와 직전 `current`를 제외한** 버전의 두 hash를 `UNLINK`한다 (직전 버전은 진행 중인 읽기와 롤백용으로 하나 남김). 중간에 실패해 포인터 없이 남은 반쪽 버전도 다음 실행 때 이 정리로 사라진다
- 쓰기/검증이 실패하면 `current`는 그대로 두고, 방금 넣은 `model_run` 행과 새 버전 키를 지운 뒤 오류로 종료한다
- 모델에 없는 유저/음식점(콜드 스타트, 새 음식점) 처리는 4일차 API의 몫이다. 이 배치는 학습에 쓰인 ID만 올린다
- 롤백: `SET rc:model:current <직전 run_id>` (자동화하지 않음)

## API
없음 (CLI + Redis 키 계약). `contracts/` 변경 없음. Redis 키 계약은 이 문서가 정본이고, 4일차에 recommend API 스펙이 인용한다.

## 인수 조건
### 단위 (DB/Redis 불필요)
- [ ] Given CLICK만 있는 쌍 When 강도를 계산하면 Then `r = 1`이다
- [ ] Given CLICK+VISIT 쌍 Then `r = 4`이다
- [ ] Given CLICK+VISIT+REVIEW(평점 3/4/5) Then `r`은 각각 5/7/9이다
- [ ] Given REVIEW 평점 1 또는 2가 있는 쌍 Then `r = 1`이다 (방문 가중치 제외)
- [ ] Given CLICK 없이 VISIT만 있는 쌍 Then `r = 4`이다 (CLICK 항은 쌍이 있으면 1)
- [ ] Given 같은 `(user, restaurant, CLICK)`이 3건 Then 쌍은 하나이고 `r = 1`이다
- [ ] Given `alpha = 10` When 신뢰도를 만들면 Then `c = 1 + 10·r`이다
- [ ] Given 섞인 순서의 같은 이벤트 집합 When 행렬을 만들면 Then 인덱스 매핑과 행렬 값이 순서와 무관하게 같고 ID는 오름차순으로 번호가 붙는다
- [ ] Given 쌍 3개 Then 행렬 모양은 `(유저 수 × 음식점 수)`이고 비영 원소 수는 쌍 수와 같다
- [ ] Given `factors=0`, `iterations=0`, `regularization=-1`, `alpha=0` 각각 When 인자를 파싱하면 Then 종료 코드 2다. 인자 없이 파싱하면 기본값(64, 0.01, 15, 10, 42)이다
- [ ] Given 파라미터 When `params`를 만들면 Then `purpose="serving"`, 위 모든 파라미터, 가중치 표, 라이브러리 버전, `input` 요약이 들어 있다
- [ ] Given float32 벡터 When 인코딩 후 디코딩하면 Then 값이 같고 바이트 길이는 `4 × factors`다
- [ ] Given 기존 버전 `{3, 5, 8}`, 새 `8`, 직전 `5` When 지울 버전을 구하면 Then `{3}`이다. 포인터가 없던 첫 실행(`직전 = None`)이면 새 버전 외 전부다
- [ ] Given `FactorTrainer` fake와 `interaction` fake 0건 When 학습 서비스를 실행하면 Then 오류이고 `model_run`/Redis 쓰기가 호출되지 않는다
- [ ] Given fake들 When 정상 실행하면 Then 호출 순서가 읽기 → 학습 → `model_run` 삽입 → 벡터 쓰기 → 개수 검증 → 포인터 전환 → 정리다
- [ ] Given 벡터 쓰기가 예외인 fake When 실행하면 Then 포인터 전환이 호출되지 않고 `model_run` 행 삭제와 새 버전 정리가 호출된다
- [ ] Given 학습 결과 When 저장하면 Then 벡터는 원래 `user_id`/`restaurant_id`를 field로 쓰고 행렬 인덱스를 노출하지 않는다
- [ ] Given `implicit` 어댑터와 두 취향 집단이 겹치지 않는 음식점 집합을 가진 작은 데이터 When 학습하면 Then 집단 A 유저는 아직 안 본 A 음식점을 B 음식점들의 **평균**보다 높게 점수 매긴다 (ALS가 구조를 배움. 소규모 데이터에서는 최댓값 비교가 잡음으로 흔들려 평균으로 정정, 2026-11-09)
- [ ] Given `implicit` 어댑터 When 같은 행렬과 `seed`로 두 번 학습하면 Then 유저/음식점 벡터가 완전히 같고, 다른 `seed`면 다르다
- [ ] Given 학습 결과 Then 유저 벡터 모양은 `(유저 수, factors)`, 음식점 벡터는 `(음식점 수, factors)`이고 값이 모두 유한하다
- [ ] Given `domain` 모듈 Then `implicit`, `redis`, `psycopg`를 import하지 않는다

### 통합 (Testcontainers: Postgres, Redis. 3개만)
- [ ] Given 빈 `rc` DB When `schema.sql`을 두 번 적용하고 `model_run`에 `params`/`metrics`(jsonb)를 넣어 읽으면 Then 오류 없이 값이 왕복되고 `metrics=NULL`도 저장된다
- [ ] Given `interaction`에 CLICK/VISIT/REVIEW 행(평점 포함, NULL 포함) When 읽으면 Then 모든 행이 `occurred_at` tz-aware로 오고 `rating`은 REVIEW만 값이다. 테이블이 없으면 "sim_users 적재 먼저" 안내 오류다
- [ ] Given 빈 Redis When 버전 1을 쓰고 전환한 뒤 버전 2, 버전 3을 차례로 쓰고 전환하면 Then 각 시점에 `current`가 해당 버전이고, 3 전환 뒤 1의 키가 사라지고 2는 남는다. 날(raw) Redis 클라이언트로 `HGET/HMGET`해 디코딩한 벡터가 쓴 값과 같고 `HLEN`이 개수와 같다. 중간에 끊긴 반쪽 버전(포인터 없음)은 다음 실행에서 정리된다

### 종단 확인 (수동)
- [ ] Given 개발 DB의 합성 이벤트 약 54만 건 When `train`을 실행하면 Then 1분 안에 끝나고(예상, 확신 약함) `model_run`에 1행, Redis에 유저 약 1만/음식점 약 1만 이하의 벡터가 있으며 `current`가 새 `run_id`다. 같은 명령을 다시 실행하면 벡터 값이 같고 `run_id`만 다르다

## 구현 범위
- 위치: recommend (기획서 5절 "학습: ALS(implicit)", 3절 아키텍처의 "학습 배치"는 recommend 소유). 헥사고날 유지
  - `domain/`: `PairSignal`, 쌍 묶기/강도/신뢰도, 인덱스, `AlsParams`, 벡터 인코딩. numpy까지만 허용, `implicit`/DB/Redis 금지
  - `application/port_out/`: `InteractionReader`, `FactorTrainer`, `VectorStore`, `ModelRunRepository`
  - `application/service/`: 학습 유스케이스 (트랜잭션/전환 순서의 주인)
  - `adapter/outbound/`: `persistence`(psycopg SQL + `schema.sql`), `cache`(Redis), `factorization`(implicit)
  - `adapter/inbound/batch/`: CLI와 조립(composition root)
- 새 의존성 (승인 필요): `psycopg[binary]>=3.2`, `scipy`(이미 `implicit`의 전이 의존성이라 lock에 있음, 직접 import하므로 명시), dev에 `testcontainers[postgres,redis]`
- `model_run`만 `schema.sql`로 만든다. `interaction` DDL은 2일차 `data/sim_users/schema.sql`이 임시로 갖고 있으므로 건드리지 않는다. `sim.*` 읽기는 평가 스펙 범위

## 비범위
- recommend API, place 연동, 콜드 스타트, 서킷 브레이커 폴백 (4일차)
- Kafka 소비와 유저 벡터 증분 갱신 (6일차)
- Alembic 도입, `interaction` DDL 이관, DB 스케줄러/크론, 모델 롤백 자동화
- 하이퍼파라미터 탐색, GPU, 100만 유저 규모 최적화
- 평가 지표 계산 (평가 스펙)

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 학습 배치는 recommend에 둔다 | 기획서가 recommend 소유로 명시. 4일차 API와 같은 코드베이스에서 인코딩/키 계약을 공유한다 | `data/` 오프라인 도구에 둠: data는 ALS 의존성이 없고 서비스 로직이 오프라인 도구로 새게 된다 |
| 이벤트를 쌍 단위로 묶고 `r`을 합산 규칙으로 계산 | 깔때기(CLICK→VISIT→REVIEW)가 쌍 안에서 중첩이라 단계가 깊을수록 강한 신호. 낮은 평점은 "가봤지만 별로"라 방문 가중치를 빼서 양성으로 밀어 올리지 않는다 | 이벤트 건별 행렬 값 합(같은 쌍을 중복 계산), 모든 이벤트 `r=1`(이진), 낮은 평점을 음수 신뢰도(implicit 불가) |
| `c = 1 + alpha·r`, `alpha = 10` | Hu et al.의 정식화. `alpha` 크기는 근거가 약한 초기값이다 (아래 "확신이 약한 부분") | `alpha = 40`(원논문 값, 카운트가 큰 데이터 기준), BM25 가중 |
| 벡터를 hash 두 개(유저/음식점) + float32 바이트로 저장 | 후보 수백 건을 `HMGET` 한 번에 가져온다. 음식점 1.2만 × 64 × 4B ≈ 3MB로 작다 | 벡터마다 키(`MGET`은 되나 키 수가 폭증, 정리 복잡), JSON 직렬화(느리고 큼), API 시작 시 전량 메모리 적재(전환 시 갱신 경로가 따로 필요) |
| 버전된 키 + `current` 포인터 한 개를 `SET` | 키 두 개를 동시에 원자적으로 바꾸는 방법이 없는데, 포인터 하나는 단일 명령이라 원자적이다. 쓰는 동안 읽기는 옛 버전을 본다 | `RENAME`으로 hash 교체(두 hash가 따로 바뀌어 순간 불일치 가능), `MULTI`로 대량 삭제 후 쓰기(공백 구간 발생) |
| 직전 버전 하나를 남기고 나머지를 지운다 | 진행 중인 읽기와 수동 롤백. 메모리는 버전당 약 6MB라 부담 없음 | 즉시 삭제(읽기 중 키 소멸), TTL 만료(실패 시 정리 보장이 약함) |
| `model_run`은 rc의 `schema.sql`(`IF NOT EXISTS`) | Alembic 도입은 SQLAlchemy 의존성, `env.py`, `interaction` 이관까지 번지는 별도 작업이라 3일차 목표(수치 확보)를 늦춘다. 2일차 승인 선례와 같다 | 지금 Alembic 도입(db-design "결정됨"과는 맞지만 범위 큼), `data/sim_users/schema.sql`에 추가(rc 소유 테이블을 data가 만드는 선례가 늘어남) |
| 서빙/평가 구분을 `params.purpose`에 담는다 | db-design 컬럼을 바꾸지 않는다 | `model_run`에 `kind` 컬럼 추가(db-design 수정 필요) |
| 단일 스레드, `random_state=seed` | 재현성 우선. 1만 유저 규모에서는 시간이 문제 되지 않을 것으로 본다 | 멀티스레드(속도), 시드 미고정 |
| 동기 `psycopg` | 배치라 async가 필요 없고 대량 읽기는 SQL이 규약이다. data/가 같은 방식을 쓴다 | SQLAlchemy async + asyncpg(기획서 스택이지만 배치에는 과함) |

## 확신이 약한 부분
- `implicit` 0.7.3이 행렬 값을 `c_ui` 그대로(결측은 1) 신뢰도로 쓰는지: 내가 알기로는 그렇지만 구현 시 소스/문서로 확인해야 한다. 다르면 `r`을 넘기는 방식으로 이 스펙의 `c` 정의만 바뀐다
- `alpha=10`, 가중치(1/3/보너스), `factors=64`는 근거 있는 값이 아니라 출발점이다. 평가 수치가 인기순 이하로 나오면 이 값부터 의심한다
- "단일 스레드면 완전 재현"은 `implicit` 내부 구현에 기댄 가정이다. 인수 조건(같은 시드 → 같은 벡터)이 실패하면 스레드/BLAS 설정부터 점검한다
