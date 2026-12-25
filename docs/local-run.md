# 로컬 실행 안내

이 문서는 README에서 옮긴 자세한 실행 명령이다. 처음 보는 사람은 README의 「빠른 시작」만 따라 해도 된다.

| 절 | 하는 일 |
|---|---|
| 1 | 서비스별 테스트를 돌린다 |
| 2 | 전체 스택을 띄우고 음식점을 적재하고 추천을 호출한다 |
| 3 | 클라이언트처럼 gateway를 거쳐 토큰으로 호출한다 |
| 4 | 리뷰 이벤트가 worker까지 가는 길을 확인한다 |
| 5 | iOS 앱을 빌드하고 테스트한다 |
| 6 | Grafana로 로그와 부하 지표를 본다 |
| 7 | 웹 지도 페이지 화면 설명 |
| 8 | 가상 스레드 측정 기록 |

## 1. 테스트만 돌리기
필요: Docker, [uv](https://docs.astral.sh/uv/), JDK 25

```bash
cp .env.example .env.dev
docker compose --env-file .env.dev up -d   # PostgreSQL(PostGIS), Redis

cd seoul_restaurant_recsys_auth && uv sync && uv run pytest          # auth
cd seoul_restaurant_recsys_rc && uv sync && uv run pytest            # recommend
cd seoul_restaurant_recsys_place && ./gradlew build                  # place (Docker 필요)
```

## 2. 처음부터 추천 호출까지 (docker compose)
필요: Docker, uv. 인프라만 쓸 때는 위의 `docker compose --env-file .env.dev up -d`면 충분하고, 아래는 앱(auth, place, recommend, recommend-worker, gateway)까지 올립니다.

```bash
# 0. 준비 (한 번)
cp .env.example .env.dev                       # 이미 있으면 생략
(cd seoul_restaurant_recsys_auth && uv run python -m scripts.generate_dev_keys)  # auth 개발 키 (.keys/, 커밋 안 됨)

# 1. 전체 기동: place Flyway가 place 스키마를, recommend의 Alembic이 rc 스키마를 만든다
docker compose --env-file .env.dev --profile app up -d --build --wait

# 2. 음식점 적재 (place DB). 실데이터 CSV가 있으면 semas, 없으면 합성 음식점
#    서울·경기·인천 파일을 한 번에 준다(합친 것이 스냅샷). 일부만 주면 20% 안전장치로 오류
(cd data && uv run python -m semas --file raw/semas_seoul_202609.csv \
  --file raw/semas_gyeonggi_202609.csv --file raw/semas_incheon_202609.csv)
#   또는 (cd data && uv run python -m seed_restaurants --count 12000 --seed 42)

# 3. 합성 유저/이벤트 적재 (rc DB, 로컬 개발용 데모). 1 이후여야 interaction 테이블이 있다
#    수도권 확대 때 합성 유저를 늘리거나 다시 만들지 않는다 (spec/features/data-capital-area.md 추천 학습: 취소).
#    이미 적재·학습된 환경이면 3·4는 건너뛴다
(cd data && uv run python -m sim_users --users 10000 --seed 42 --end 2026-10-01)

# 4. 학습 -> Redis에 벡터, rc:model:current 전환
docker compose --env-file .env.dev --profile app run --rm recommend \
  python -m app.adapter.inbound.batch train

# 5. 추천 호출 (기본 engine=taste: place 안에서 취향 + 거리 + 평판)
BBOX=126.97,37.55,127.00,37.58
curl -s "localhost:8080/api/v1/places/recommend?bbox=$BBOX&limit=10" -H 'X-User-Id: 8999999999' # popularity (취향 없는 유저: 평판 → 가까운 순)
curl -s "localhost:8080/api/v1/places/recommend?bbox=$BBOX&limit=10"                           # popularity (비로그인)
#    최애를 저장하거나(PUT /api/v1/places/preferences) 리뷰를 남긴 유저는 preference. recommend를 꺼도 같다
#    ALS로 보려면 place를 PLACE_RECOMMEND_ENGINE=als 로 띄운다. 그때 합성 유저(1,000,000부터)는 als,
#    recommend를 멈추면 popularity(장애 폴백)
#    PLACE_RECOMMEND_ENGINE=als docker compose --env-file .env.dev --profile app up -d place
#    curl -s "localhost:8080/api/v1/places/recommend?bbox=$BBOX&limit=10" -H 'X-User-Id: 1000000'   # als

# (한 번) 가짜 기록 정리: rc interaction 의 user_id >= 1000000 과 sim 스키마. --yes 가 없으면 개수만 보여 준다
(cd data && uv run python -m sim_users purge)
```

오래 도는 컨테이너는 모두 `restart: unless-stopped`라 OrbStack(Docker)을 다시 켜면 자동으로 살아납니다. 처음이거나 `docker compose stop`/`down` 한 뒤에는 `up`이 필요합니다.

## 3. gateway 경유 호출 (포트 9000)
위 1~4를 마친 뒤, 클라이언트처럼 gateway(Kong)를 거쳐 토큰으로 호출합니다. gateway는 토큰을 검증해 `X-User-Id`를 넣고, 클라이언트가 보낸 `X-User-Id`는 지웁니다.

```bash
BBOX=126.97,37.55,127.00,37.58
curl -s localhost:9000/api/v1/auth/signup -H 'Content-Type: application/json' \
  -d '{"email":"me@example.com","password":"pass1234word"}'                       # 201 (처음 한 번)
TOKEN=$(curl -s localhost:9000/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"me@example.com","password":"pass1234word"}' | jq -r .result.accessToken)
curl -s "localhost:9000/api/v1/places/recommend?bbox=$BBOX&limit=10" -H "Authorization: Bearer $TOKEN"   # popularity (취향 없는 신규 유저)
DEV=$(cd seoul_restaurant_recsys_auth && uv run python -m scripts.issue_dev_token --sub 1000000)          # 합성 유저 개발 토큰 (15분)
curl -s "localhost:9000/api/v1/places/recommend?bbox=$BBOX&limit=10" -H "Authorization: Bearer $DEV"     # popularity (engine=als 면 als)
curl -s "localhost:9000/api/v1/places/recommend?bbox=$BBOX&limit=10"                                     # popularity (비로그인)
curl -s "localhost:9000/api/v1/places/recommend?bbox=$BBOX&limit=10" -H 'Authorization: Bearer abc'      # 401 GATEWAY_INVALID_TOKEN
curl -s -X POST localhost:9000/internal/v1/rank                                                          # 404 GATEWAY_NOT_FOUND (내부 API 비노출)
```

- 종단 확인 한 번에: `sh gateway/smoke.sh` (실패 시 종료 코드 1. 마지막에 recommend를 잠깐 pause해도 추천이 그대로인지 본다. 가입시킨 계정은 끝날 때 지운다)
- 개발 토큰: `issue_dev_token --sub <id> [--expired] [--wrong-key]`. 합성 유저는 로그인할 수 없어서 gateway 경유 개발 토큰과 만료/위조 토큰은 이 스크립트로 확인합니다
- `.keys/public.pem`이 없으면 gateway가 기동하지 않습니다(compose `bind source path does not exist` 오류. `generate_dev_keys` 먼저). 키를 다시 만들면 auth와 gateway를 재시작하세요

## 4. 리뷰 등록 → 추천 변화 (Redis Streams)
`--profile app`이면 recommend-worker도 함께 뜹니다. 반영 별점(가장 최근 방문의 별점)이 바뀌면 place가 커밋 뒤에 Redis 스트림 `place.visit-rating-changed`에 이벤트를 넣고(`XADD`, 필드 `payload` = 계약 JSON), recommend-worker가 소비자 그룹 `recommend-worker`로 읽어 `rc.interaction`에 저장한 다음 그 유저의 벡터를 아이템 벡터는 고정한 채 다시 계산(fold-in)해 서빙 중인 모델의 Redis에 씁니다. 기본 engine=taste에서는 추천이 place의 리뷰를 바로 읽으므로, 신규 유저는 첫 5점 리뷰로 `popularity`에서 `preference`로 바뀝니다(engine=als면 worker 반영 뒤 `als`).

```bash
# 위 1·2(음식점 적재)를 마친 뒤. 가입 → 리뷰 3건 → preference 전환·순서 변화 → 같은 가게 옛 날짜 일기(201, 이벤트 없음)·401 → interaction 3행 → worker 재시작 후에도 3행
#   → worker 정지 중 리뷰는 스트림에 남았다가 재기동 후 반영(10) → 미확인 0(11). 끝나면 만든 계정·리뷰를 지우고 통계를 다시 계산
sh infra/e2e/review_changes_recommend.sh
docker compose --env-file .env.dev logs -f recommend-worker    # 기동 로그(stream·group·consumer), 이벤트별 처리 로그

# 스트림 길이(최근 약 1만 건만 보관, MAXLEN ~ 10000)와 소비자 그룹의 미확인(PEL) 수
docker compose --env-file .env.dev exec redis redis-cli XLEN place.visit-rating-changed
docker compose --env-file .env.dev exec redis redis-cli XPENDING place.visit-rating-changed recommend-worker
docker compose --env-file .env.dev exec redis redis-cli XINFO GROUPS place.visit-rating-changed
```

- 스트림은 첫 `XADD`가 만들고, 그룹은 worker가 기동 시 `XGROUP CREATE … 0 MKSTREAM`으로 만듭니다(worker보다 먼저 쌓인 이벤트도 처리). worker는 고정 소비자 이름 `worker-1`(`RC_WORKER_CONSUMER`)로 자기 미확인분을 먼저 처리하고, 60초마다 `XAUTOCLAIM`으로 다른 이름에 남은 미확인분을 가져옵니다. 처리 후 `XACK`(최소 한 번 + `eventId` 멱등)
- Kafka에서 옮겨 온 개발 PC라면 남은 볼륨을 지워도 됩니다: `docker volume rm seoul_restaurant_recsys_kafkadata` (`--profile kafka`와 호스트 포트 9094는 없어졌습니다)
- 메모리(`docker stats --no-stream`, app+obs profile 같은 기동 상태): 전환 전 합계 1,674.8MiB(kafka 410.7MiB 포함) → 전환 후 1,291.6MiB(**-383.2MiB**). redis는 14.3 → 15.2MiB(+0.9MiB). 컨테이너별 값은 측정 시점마다 흔들립니다
- 한계(발행 유실): 발행은 리뷰 커밋 후 동기 `XADD`(Redis 명령 타임아웃 200ms)이고, Redis 장애 중 실패한 이벤트는 WARN 로그만 남기고 잃습니다(리뷰는 201로 저장됨). 스트림이 1만 건을 넘게 쌓이면 가장 오래된 미처리 엔트리가 잘립니다(`reason=trimmed` 로그). 아웃박스·DLQ는 범위 밖이고, 그 리뷰는 `rc.interaction`에 들어가지 않으므로 다음 학습으로도 복구되지 않습니다
- 한계(학습 전환 경합): 학습이 `interaction`을 읽은 뒤부터 `rc:model:current`가 바뀌기 전까지 들어온 이벤트는 이전 run에만 반영되고 새 run의 벡터에서는 빠집니다(그 유저의 다음 이벤트나 다음 학습에서 복구)

- 포트(호스트): gateway 9000(외부 진입점). auth 8000, recommend 8001(내부 API 직접 확인용), place 8080, postgres 5432, redis 6379는 `127.0.0.1`에만 열려 있어 같은 PC에서의 직접 디버깅만 가능합니다(다른 PC에서 DB 클라이언트로 붙을 수 없음. 같은 PC의 `data/` 도구·`uv run pytest`·DB 클라이언트는 `localhost`로 그대로 동작)
- Redis 영속: 이름 있는 볼륨 `redisdata` + AOF(`appendfsync everysec`)라 `down`/`up`, 컨테이너 재생성, 재부팅 뒤에도 학습 모델(`rc:model:*`)과 fold-in 벡터가 남습니다(잃는 범위 최대 약 1초). 리뷰 이벤트 스트림(`place.visit-rating-changed`)과 소비자 그룹·미확인분도 같은 이유로 남습니다. 모델 초기화가 필요하면 `docker compose down -v`(모든 볼륨 삭제) 또는 재학습(4)
- 로그 로테이션: 모든 서비스가 `json-file` 드라이버에 `max-size 10m`, `max-file 3`(컨테이너당 최대 약 30MB). `docker compose logs`와 Alloy 수집은 그대로입니다
- compose 정적 검사: `sh infra/compose_check.sh` (Docker 데몬 불필요, compose CLI와 jq만. gateway를 뺀 포트의 `127.0.0.1` 바인딩, Redis 볼륨·AOF, 로그 로테이션을 확인하고 어기면 종료 코드 1). 다른 파일 검사는 `sh infra/compose_check.sh -f <파일>`. CI(`ci-python.yml`의 `compose-check` job)에서도 돈다. 검사 자체의 테스트는 `sh infra/compose_check_test.sh`(임시 사본 변이, jq 1.7·1.8 모두 동작)
- 학습 전에 5를 호출해도 `strategy=popularity`로 200입니다. 학습을 다시 해도 recommend를 재시작할 필요가 없습니다(요청마다 `rc:model:current`를 읽음)
- 학습 결과 확인: `curl -s -X POST localhost:8001/internal/v1/rank -H 'X-User-Id: 1000000' -H 'Content-Type: application/json' -d '{"candidateIds":[13,17,19]}'` 의 `modelRunId`
- 합성 유저에게 이벤트가 없으면 `als`가 나오지 않습니다. 그때는 rc DB에서 `SELECT user_id FROM interaction LIMIT 1`로 고르세요.
- API를 GUI로 확인하려면 [Bruno](https://www.usebruno.com/)에서 `bruno/` 폴더를 컬렉션으로 열고 환경 `local`을 고르세요 (auth 가입→로그인→갱신, place 조회/추천, recommend 내부 API, 헬스체크, gateway 경유). CLI: `cd bruno && npx @usebruno/cli run --env local -r --env-var devToken=$DEV` (`gateway/4`가 개발 토큰을 쓴다. gateway 폴더만: `npx @usebruno/cli run gateway --env local --env-var devToken=$DEV`)

### 회원 탈퇴 (auth.user-deleted)
탈퇴하면 auth가 계정을 지우면서 아웃박스에 이벤트를 남기고, Redis 스트림 `auth.user-deleted`로 발행합니다. place와 recommend-worker가 각자의 소비자 그룹으로 읽어 그 유저의 데이터를 지웁니다. Redis가 멈춰 있어도 탈퇴는 되고, 돌아오면 발행합니다.

```bash
# 영업 중인 음식점이 1곳 이상 있어야 합니다. 가입 → 로그아웃 → 리뷰·폴더·취향 → 탈퇴 → 세 DB와 Redis에서 삭제 확인
sh infra/e2e/account_deletion.sh
```

## 5. iOS 앱
Xcode, `brew install xcodegen`이 필요합니다. 백엔드는 위처럼 로컬 gateway(`localhost:9000`)를 띄워 두고 씁니다.

```bash
cd front
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # NAVER_MAP_CLIENT_ID 입력 (없어도 빌드·테스트는 됨)
sh scripts/test.sh                                           # XcodeGen 생성 + Core swift test + 앱 xcodebuild test
```
NCP 콘솔 Maps 애플리케이션에 iOS Bundle ID `com.llamaw.tastile`을 등록해야 지도가 뜹니다. iOS는 CI 없이 로컬 테스트 결과를 PR에 붙입니다. 자세한 내용은 [front/README.md](../front/README.md)

## 6. 관측 (Grafana)
로그(Loki)와 k6 지표(Prometheus)를 Grafana 대시보드 하나로 본다. 앱과 별도 `obs` profile이라 필요할 때만 켠다.

```bash
docker compose --env-file .env.dev --profile app --profile obs up -d --wait
sh infra/observability/smoke.sh
open http://127.0.0.1:3000/d/tastile        # 익명 Admin (127.0.0.1에만 열림)
```

- 모든 서비스가 JSON 한 줄 로그를 남긴다(`requestId`, `message="request completed"`, `durationMs` 등). 대시보드 `요청 id` 칸에 응답 헤더 `X-Request-Id`를 넣으면 gateway → place → recommend → worker 로그를 이어 본다
- 패널: 요청 수·4xx/5xx·p95, 타일 캐시 적중률, 추천 전략(als/popularity) 비율, 추천 폴백, worker 처리량·지연, k6 처리량·p95·에러율. 구성과 주의점은 [infra/observability/README.md](../infra/observability/README.md)
- gateway(Kong)는 워커 2개로 돈다(`KONG_NGINX_WORKER_PROCESSES=2`, 메모리 약 1GiB → 약 180MiB)

## 7. 웹 지도 페이지 (`http://localhost:9000/map/`)
지도를 움직이면 화면(bbox) 안 추천 20개가 마커와 목록으로 바뀝니다. 상태 줄에 응답의 `strategy`(`popularity`/`preference`/`als`)를 그대로 보여 줍니다. 스펙: [web-map-page](../spec/features/web-map-page.md)

아래 두 화면은 ALS가 기본이던 때(2026-12-11 이전) 찍었습니다. 지금 기본(engine=taste)에서는 합성 유저 토큰도 `popularity`이고, `PLACE_RECOMMEND_ENGINE=als`로 띄우면 같은 화면이 나옵니다.

![비로그인: 서울시청 줌 15, 인기순 추천 20개](../docs/img/map-popularity.png)
*비로그인 (`popularity`). 상태 줄의 `X-Request-Id`를 대시보드 `요청 id`에 넣으면 이 요청의 gateway·place·recommend 로그가 나온다*

![합성 유저 1000000 토큰: 같은 화면, ALS 개인화 추천](../docs/img/map-als.png)
*합성 유저 1000000의 개발 토큰 (`als`): 같은 화면에서 추천 목록이 바뀐다*

![줌 16: 지도 영역 1060×816을 덮는 타일 20개, X-Cache 전부 HIT](../docs/img/map-tiles-z16.png)
*줌 16 타일 (주황 점 = 타일 API의 영역 안 음식점, 번호 마커 = 추천): 화면을 덮는 타일 20개를 불러 그린다. 한 번 불린 타일이라 모두 `HIT`*

## 8. 부록: place 가상 스레드 끔/켬 측정
같은 세션(2026-12-03 21:29~21:39, `model_run` 5)에서 끔·켬을 이어서 측정했습니다.

| VU | 끔 req/s · p95 | 켬 req/s · p95 | 출처 |
|---|---|---|---|
| 30 | 721.93 · 63.88ms | 745.83 · 63.56ms | [끔](../loadtest/results/recommend-vt-off-1203-2129.json), [켬](../loadtest/results/recommend-vt-on-1203-2134.json) |
| 50 | 652.51 · 111.77ms | 580.49 · 125.59ms | [끔](../loadtest/results/recommend-vt-off-1203-2131.json), [켬](../loadtest/results/recommend-vt-on-1203-2137.json) |

차이는 VU 30에서 +3%, VU 50에서 -11%로 방향이 일정하지 않아 측정 간 편차 수준으로 봅니다. 두 경우 모두 recommend CPU가 약 1.2코어(119~132%)에서 포화되고 place는 56~68%라, place의 요청 스레드 모델을 바꿔도 처리량이 늘지 않습니다([results/cpu-1203.md](../loadtest/results/cpu-1203.md)). 기본값은 끔(`PLACE_VIRTUAL_THREADS=false`)으로 둡니다. 이 세션 값은 위 대표 수치(21:56~)와 다른 세션이라 서로 비교하지 않습니다.
