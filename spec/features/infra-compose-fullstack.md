# compose 전체 기동 (recommend 컨테이너화 + 추천 호출까지)

- 서비스: recommend, place, infra / 관련 일차: 4일차 (3/3)
- 상태: 승인 (2026-11-12)
- 선행: [infra-dockerize-services.md](infra-dockerize-services.md) (auth/place Dockerfile, `app` profile), [recommend-rank-api.md](recommend-rank-api.md), [place-recommend.md](place-recommend.md)

## 목적
`docker compose` 하나로 postgres, redis, auth, place, recommend를 올리고, 데이터 적재 → 학습 → 추천 호출까지 처음부터 따라 할 수 있게 한다.

## 기존 스펙과의 관계
[infra-dockerize-services.md](infra-dockerize-services.md)는 구현 완료·체크된 스펙이라 고치지 않고 이 문서가 이어 받는다. 그 스펙의 비범위 "recommend Dockerfile"을 여기서 다룬다. profile 방식(`app`), 비root 실행, 키 볼륨 마운트 결정은 그대로 따른다.

## 동작

### recommend Dockerfile (`seoul_restaurant_recsys_rc/Dockerfile`, `.dockerignore`)
- auth와 같은 패턴: `python:3.12-slim` + uv 멀티스테이지, `uv sync --frozen --no-dev --no-install-project`, 비root(`uid 10001`)
- 복사: `app/`, `migrations/`, `alembic.ini`
- 런타임 스테이지에 `libgomp1`(OpenMP 런타임)을 설치한다. `python:3.12-slim`에는 없어 `import implicit`가 실패한다 (구현 중 확인, 2026-11-14 스펙 반영). arm64 휠은 제공되어 컴파일러는 필요 없다
- 기본 명령: `alembic upgrade head && uvicorn app.main:app --host 0.0.0.0 --port 8000`
- `.dockerignore`: `.venv`, `tests`, `.pytest_cache`, `.ruff_cache`, `__pycache__`, `.git`
- 학습 배치는 같은 이미지에서 명령만 바꿔 실행한다 (아래)

### docker-compose.yml 변경
| 대상 | 변경 |
|---|---|
| `redis` | `healthcheck: redis-cli ping` (5s 간격, 10회) 추가. recommend가 `service_healthy`로 기다리기 위해 |
| `recommend` (신규) | `build: ./seoul_restaurant_recsys_rc`, `profiles: ["app"]`, 환경변수 `RC_DB_URL=postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@postgres:5432/rc`, `REDIS_URL=redis://redis:6379/0`, `depends_on: postgres(service_healthy), redis(service_healthy)`, 포트 `8001:8000`(디버깅용 호스트 노출), `healthcheck`는 `/health/ready`를 `python -c "urllib.request..."`로 호출(slim 이미지에 curl 없음) |
| `place` | 환경변수 `RECOMMEND_BASE_URL=http://recommend:8000` 추가. **recommend에 `depends_on`을 걸지 않는다**: recommend가 없어도 place는 인기순으로 동작해야 하기 때문 |
| `auth` | 변경 없음 |

- 포트 정리: auth 8000, recommend 8001, place 8080 (호스트 기준)
- `restart` 정책은 넣지 않는다 (개발 compose에서 기동 실패가 재시작 루프로 가려지면 안 됨)

### 기존 Dockerfile 개선 (필요한 것만)
| 항목 | 현재 | 변경 | 이유 |
|---|---|---|---|
| uv 이미지 | auth `ghcr.io/astral-sh/uv:latest` | auth·recommend 모두 `ghcr.io/astral-sh/uv:0.12.23` 고정 (로컬 `uv --version`과 같은 값) | `latest`는 빌드 시점마다 바뀌어 `uv.lock` 해석이 달라질 수 있다. 같은 커밋이 같은 이미지가 되게 한다 |
| auth healthcheck | 없음 | compose에 `/health/ready` healthcheck 추가 (recommend와 같은 방식) | `docker compose up --wait`로 "다 떴는지" 한 번에 확인 |
| place healthcheck | 없음 | **넣지 않음** | place에는 `/health/*`가 아직 없다 (`api.md` 규약 미준수, 승인 질문 3번). actuator 도입은 이 범위가 아님 |
| place Dockerfile | 그대로 | 변경 없음 | 문제 없음 |

### 학습 배치 1회 실행
```bash
docker compose --env-file .env.dev --profile app run --rm recommend \
  python -m app.adapter.inbound.batch train
```
- `run`은 이미지의 기본 명령(마이그레이션 + uvicorn)을 대체한다. 마이그레이션은 앞서 `up`한 recommend 컨테이너가 이미 실행했다
- 환경변수는 compose의 recommend 정의를 그대로 쓴다 (컨테이너 네트워크의 `postgres`, `redis`)
- 학습 후 recommend API는 재시작할 필요가 없다 (요청마다 `rc:model:current`를 읽음)
- 평가(`evaluate`)도 같은 방식으로 실행할 수 있지만 이 스펙의 확인 대상은 아니다

### 데이터 적재
- `data/` 도구는 지금처럼 **호스트에서 `uv run`** 으로 실행한다. compose가 postgres를 `5432`로 노출하고 있어 기본 접속값(`localhost:5432`)이 그대로 맞는다
- 컨테이너화하지 않는 이유: 오프라인 일회성 도구이고, `data/raw/` 원본 CSV(대용량, 미추적)를 이미지/볼륨으로 넘기는 비용이 이득보다 크다

### 처음부터 추천 호출까지 (README에 옮길 실행 순서)
```bash
# 0. 준비 (한 번)
cp .env.example .env.dev                       # 이미 있으면 생략
(cd seoul_restaurant_recsys_auth && uv run python -m scripts.generate_dev_keys)  # auth 키

# 1. 전체 기동: place Flyway가 place 스키마를, recommend Alembic이 rc 스키마를 만든다
docker compose --env-file .env.dev --profile app up -d --build --wait

# 2. 음식점 적재 (place DB). 실데이터 CSV가 있으면 semas, 없으면 합성 음식점
(cd data && uv run python -m semas --file data/raw/<파일>.csv)
#   또는 (cd data && uv run python -m seed_restaurants --count 12000 --seed 42)

# 3. 합성 유저/이벤트 적재 (rc DB). 1 이후여야 interaction 테이블이 있다
(cd data && uv run python -m sim_users --users 10000 --seed 42 --end 2026-10-01)

# 4. 학습 → Redis에 벡터, rc:model:current 전환
docker compose --env-file .env.dev --profile app run --rm recommend \
  python -m app.adapter.inbound.batch train

# 5. 추천 호출 (합성 유저 ID는 1,000,000부터)
BBOX=126.97,37.55,127.00,37.58
curl -s "localhost:8080/api/v1/places/recommend?bbox=$BBOX&limit=10" -H 'X-User-Id: 1000000'   # strategy=als
curl -s "localhost:8080/api/v1/places/recommend?bbox=$BBOX&limit=10" -H 'X-User-Id: 1'         # popularity (신규 유저)
curl -s "localhost:8080/api/v1/places/recommend?bbox=$BBOX&limit=10"                           # popularity (비로그인)
docker compose --env-file .env.dev stop recommend
curl -s "localhost:8080/api/v1/places/recommend?bbox=$BBOX&limit=10" -H 'X-User-Id: 1000000'   # popularity (폴백)
```
- 2·3단계의 정확한 인자는 각 data 스펙의 CLI가 정본이다. 위 bbox(광화문~동대문 부근)는 예시이며 합성 음식점 분포에 따라 바꾼다
- 학습 전(4단계 이전)에 5를 호출해도 `popularity`로 200이다

## 인수 조건
이 스펙은 설정 파일이 대상이라 단위 테스트가 없다. 아래는 테스터가 직접 재실행하는 확인 항목이다.
- [ ] Given `.dockerignore` When recommend 이미지를 빌드하면 Then 성공하고 이미지에 `.venv`, `tests`가 없으며 프로세스가 root가 아니다
- [ ] Given 빈 볼륨(`docker compose down -v` 후) When 1단계 Then `--wait`가 성공하고 recommend `GET :8001/health/ready`가 200, `rc` DB에 `interaction`, `model_run`, `alembic_version`이 있다
- [ ] Given 1단계 직후(학습 전) When 5단계 첫 curl Then `200`, `strategy=popularity`
- [ ] Given 1~4단계 완료 Then 5단계의 네 호출이 각각 `als`, `popularity`, `popularity`, `popularity`이고 마지막(폴백) 호출이 1초 안에 끝난다
- [ ] Given 학습 완료 When recommend를 재시작하지 않고 4단계를 한 번 더 실행하면 Then 다음 rank 응답의 `modelRunId`(`:8001/internal/v1/rank` 직접 호출로 확인)가 새 값이다
- [ ] Given profile 없이 `docker compose --env-file .env.dev up -d` Then postgres/redis만 뜬다 (기존 동작 유지, redis는 healthy)
- [ ] Given auth, recommend Dockerfile Then uv 이미지 태그가 `latest`가 아니다

## 비범위
- data 도구 컨테이너화, compose 안 일회성 seed 서비스
- place `/health/*` 추가와 actuator (승인 질문 3번)
- 운영용 compose, `restart` 정책, 리소스 제한, 이미지 레지스트리/CI 빌드
- gateway(5일차), Kafka/worker(6일차)
- README 본문 수정 (실행 순서는 구현 PR에서 README에 옮긴다)

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 별도 스펙 `infra-compose-fullstack.md` | 기존 컨테이너화 스펙은 구현·체크 완료라 기록으로 남긴다 | 기존 스펙 갱신(완료 기록과 새 범위가 섞임) |
| recommend도 `app` profile | 기존 profile 결정과 같음. 로컬 `uv run` 개발 흐름 유지 | 항상 기동 |
| 마이그레이션을 recommend 컨테이너 기동 시 실행 | auth와 같은 패턴. 인스턴스 1개라 경합 없음. 3단계(sim 적재)가 테이블을 필요로 하므로 `up`이 먼저 만든다 | 별도 migrate 일회성 서비스(MVP에 과함), 학습 배치에서 실행(sim 적재가 먼저라 늦음) |
| place → recommend `depends_on` 없음 | 폴백 설계상 place는 recommend 없이 떠야 한다. 종단 확인의 "recommend 정지 → 폴백"과도 맞다 | `depends_on: recommend`(recommend 장애 시 place도 못 뜸) |
| 학습은 `docker compose run --rm recommend …` | 같은 이미지·같은 환경변수·같은 네트워크. 추가 서비스 정의가 없다 | compose에 `train` 서비스 + profile(정의 중복), 호스트 `uv run`(호스트에서 `implicit` 빌드 필요, 접속 주소 다름) |
| data 적재는 호스트 `uv run` | 일회성 오프라인 도구, 원본 CSV를 컨테이너로 넘길 이유가 없다. 포트가 이미 노출돼 있다 | data 이미지/compose 서비스 |
| recommend 호스트 포트 8001 | auth가 8000을 쓴다. 내부 API지만 개발 중 직접 호출해 확인할 수 있게 노출 | 노출 안 함(직접 확인 불가) |
| uv 이미지 버전 고정 | 재현 가능한 빌드 | `latest` 유지 |
| 앱 healthcheck는 python urllib | slim 이미지에 curl이 없다. 패키지 설치로 이미지를 키우지 않는다 | `apt-get install curl` |

## 확신이 약한 부분
- ~~`implicit` arm64 휠 여부~~ → 확인됨: 휠은 있고 런타임에 `libgomp1`만 필요했다 (위 Dockerfile 절)
- 컨테이너 안 학습 시간이 호스트(약 1분 예상)와 비슷할지 모른다 (Docker Desktop CPU/메모리 할당에 따름)
- `uv run python -m scripts.generate_dev_keys`가 auth 키 생성의 정확한 명령인지 README로 확인하지 않았다 (스크립트 파일은 `seoul_restaurant_recsys_auth/scripts/generate_dev_keys.py`에 있음)
- 합성 유저 `1000000`에게 이벤트가 하나도 없으면 벡터가 없어 `popularity`가 나온다. 그때는 `SELECT user_id FROM interaction LIMIT 1`(rc DB)로 고른다. 예시 bbox에 합성 음식점이 충분한지도 데이터에 따라 다르다

승인 질문 번호는 [recommend-rank-api.md](recommend-rank-api.md#승인-질문-4일차-스펙-3개-공통-번호)의 공통 목록이다.
