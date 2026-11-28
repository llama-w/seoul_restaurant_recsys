# k6 부하 테스트
- 서비스: loadtest (place·recommend·gateway 대상) / 관련 일차: 7 (D7-T3)
- 상태: 승인됨 (2026-11-28)
- 선행: [infra-observability](infra-observability.md) (대시보드 확인), [infra-json-logging](infra-json-logging.md)
- 승인 질문: [infra-observability](infra-observability.md)의 "7일차 승인 질문" 5, 6, 7번

## 목적
기획서 §10의 "추천 API p95 응답 시간·초당 처리량"과 "타일 캐시 적용 전/후 응답 시간·적중률"을 재현 가능한 스크립트로 재고, 부하 중 지표를 Grafana에서 본다.

## 동작

### 실행 환경
- k6는 compose `loadtest` profile의 컨테이너(`grafana/k6`, 태그 고정)로 실행하고, 대상은 gateway 내부 주소 `http://gateway:8000`이다 (클라이언트와 같은 경로: Kong JWT 검증 → place → recommend)
- 결과는 `-o experimental-prometheus-rw`로 Prometheus(`http://prometheus:9090/api/v1/write`)에 보내고, `K6_PROMETHEUS_RW_TREND_STATS=p(50),p(95),p(99),max`
- 모든 실행에 `--tag testid=<시나리오>-<MMDD-HHMM>`을 붙여 대시보드에서 실행을 고른다
- gateway에 호출 제한이 없으므로(5일차 결정) 결과는 순수 처리 능력이다. k6와 서비스가 같은 Docker VM CPU를 나눠 쓰는 점은 측정 조건에 적는다

```bash
# 전제: --profile app --profile obs 기동, 음식점 적재, 합성 유저 적재, 학습 완료
sh loadtest/run.sh recommend 30     # VU 30
sh loadtest/run.sh tiles 30
```
`run.sh`가 하는 일: 토큰 발급(recommend) → 타일 캐시 키 삭제(tiles) → `docker compose --profile loadtest run --rm k6 run ...` → 요약 JSON 경로 출력.

### 파일
| 파일 | 내용 |
|---|---|
| `loadtest/run.sh` | 위 실행 래퍼 (인자: 시나리오, VU 수) |
| `loadtest/issue_tokens.sh` | Redis 현재 모델의 유저 벡터 키에서 유저 id 앞 50개를 골라(`rc:model:current` → `HKEYS rc:model:{run}:users`, 정렬) auth의 `scripts.issue_dev_token --sub`으로 토큰을 발급해 `loadtest/.tokens.json`(gitignore)에 쓴다. 토큰 TTL이 15분이라 실행마다 새로 만든다 |
| `loadtest/lib/screens.js` | 서울 중심점 20곳(강남역, 홍대입구, 종로, 성수, 여의도 ...) 고정 목록, 시드 고정 난수, 화면 bbox 생성, 경위도 → z16 타일 번호 변환 |
| `loadtest/recommend.js` | 추천 시나리오 |
| `loadtest/tiles.js` | 캐시 전/후 시나리오 |
| `loadtest/results/<testid>.json` | `handleSummary`가 쓰는 요약 (커밋) |
| `loadtest/README.md` | 실행법, 측정 조건 기록 방법 |

### 시나리오 1: 추천 (`recommend.js`)
- 요청: `GET /api/v1/places/recommend?bbox=<화면>&limit=20`, `Authorization: Bearer <토큰>` (VU마다 토큰 하나, `__VU % 50`)
- 화면: 중심점 하나를 고르고 ±300m 흔든 뒤 가로 0.02° × 세로 0.012°(약 1.8km × 1.3km, 줌 15 화면 근사) bbox
- 부하 모델: 닫힌 모델 `constant-vus`. 두 시나리오를 이어 붙인다
  - `warmup`: 30초, 같은 VU 수 (요약 수치에서 뺀다)
  - `measure`: 2분, `startTime: 30s`
- VU 수는 인자로 받고 10, 30, 50 세 번 돌린다. 대표 수치는 "에러율 1% 미만인 가장 높은 VU에서의 처리량과 p95"
- 체크: 상태 200, `code == 200`, `strategy`가 `als`(유저 벡터가 있는 유저만 고르므로). `strategy` 값별 카운터(`rec_strategy{strategy=...}`)를 남긴다 — `popularity`가 나오면 폴백이 일어난 것
- 임계값(실패 표시만, 중단하지 않음): `http_req_failed{scenario:measure} < 0.01`, `checks{scenario:measure} > 0.99`

### 시나리오 2: 타일 캐시 전/후 (`tiles.js`)
캐시를 끄는 설정을 만들지 않고, **같은 쿼리를 캐시 없이 타는 bbox API**와 비교한다. 타일 API는 타일 bbox로 `findActiveInBbox(bbox, null, 100)`을 부르므로 `GET /api/v1/places?bbox=<그 타일의 bbox>&limit=100`과 DB 쿼리가 같다.

- 타일 선택(두 시나리오 공통, 시드 고정): 80%는 중심점 주변 hot 타일 50개 중 하나, 20%는 서울 범위(경도 126.76~127.18, 위도 37.41~37.70) z16 타일 중 무작위
- 순서 (`startTime`으로 이어 붙임, VU 수 같음)
  1. `warmup` 30초: 두 API를 반반 (DB 버퍼 캐시를 데움)
  2. `before` 2분: bbox API, 비로그인, 태그 `endpoint=bbox`
  3. `after` 2분: 타일 API, 비로그인, 태그 `endpoint=tile`
- `run.sh`가 시작 전에 Redis의 `place:tile:v1:*` 키를 지운다 (warmup에서 채워지는 것은 허용)
- 커스텀 지표: `tile_cache_hit`(Rate, `X-Cache == HIT`), `tile_duration`(Trend, 태그 `cache=HIT|MISS|BYPASS`)
- 비교 수치: `before` 대 `after`의 p50/p95/처리량, `after`의 적중률, `after` 안의 HIT 대 MISS p95

### 요약 JSON (`handleSummary`)
```json
{
  "testid": "recommend-1121-1530",
  "scenario": "recommend",
  "conditions": { "vus": 30, "measureSeconds": 120, "gitSha": "abc1234", "kongWorkers": 2,
                  "restaurants": 140000, "modelRunId": 7, "dockerCpus": 8, "dockerMemGiB": 16 },
  "measure": { "reqs": 0, "rps": 0, "p50": 0, "p95": 0, "p99": 0, "max": 0, "failedRate": 0 },
  "byEndpoint": { "bbox": {}, "tile": {} },
  "tile": { "hitRate": 0, "hitP95": 0, "missP95": 0 },
  "strategy": { "als": 0, "popularity": 0 }
}
```
- 단위: ms, 비율은 0~1
- `conditions`의 값은 `run.sh`가 환경변수로 넘긴다 (`git rev-parse --short HEAD`, `docker info`, place DB 음식점 수, `rc:model:current`)
- 같은 testid가 Prometheus에도 있어 대시보드와 요약 JSON을 맞춰 볼 수 있다

### 가상 스레드 비교 (승인 질문 10번, 2026-11-28 추가)
- place의 가상 스레드(`spring.threads.virtual.enabled`)를 끈 상태(현재 기본)와 켠 상태로 같은 추천 시나리오를 VU 30, 50에서 각 1회 측정한다
- 설정은 환경변수 `PLACE_VIRTUAL_THREADS`(기본 `false`)로 compose에서 바꾼다. 코드 경로는 바꾸지 않는다
- 비교 항목: p95, 처리량, 에러율, place 컨테이너 메모리. Hikari 풀 크기는 두 실행에서 같게 두고 값을 기록한다 (가상 스레드를 켜면 병목이 DB 커넥션 풀로 옮겨갈 수 있음)
- 결론(기본값을 켤지)은 측정 후 팀장이 사용자에게 보고하고 정한다. 이번 태스크에서는 기본값을 바꾸지 않는다

## 인수 조건

### 순수 함수 (k6 없이 Node 또는 k6 단위 실행, `loadtest/lib/screens_test.js`)
- [ ] Given 서울시청 (126.9780, 37.5665) When z16 타일 번호 Then (55883, 25378) (6일차 스펙의 값)
- [ ] Given 같은 시드 When 화면 bbox 1000개 생성 Then 두 번 결과가 같고 모두 `minLng < maxLng`, `minLat < maxLat`, 서울 범위 안
- [ ] Given 타일 (16, 55883, 25378) When 타일 bbox Then place `Tile.toBoundingBox`와 같은 경계 (소수 6자리까지)
- [ ] Given 타일 선택 10000번 Then hot 타일 비율이 0.8 ± 0.02

### 실행 (Docker)
- [ ] Given 전체 기동·학습 완료 When `sh loadtest/run.sh recommend 10` Then 종료 코드 0, `loadtest/results/recommend-*.json`이 생기고 `measure.rps > 0`, `measure.p95 > 0`, `strategy.als > 0`
- [ ] Given 같은 실행 When Prometheus `k6_http_reqs_total{testid="<testid>"}` Then 값이 있다
- [ ] Given `sh loadtest/run.sh tiles 10` Then 요약의 `byEndpoint.bbox`, `byEndpoint.tile`이 모두 있고 `tile.hitRate`가 0~1 사이
- [ ] Given 토큰 파일 When `git status` Then `loadtest/.tokens.json`이 추적되지 않는다
- [ ] Given 학습 전(Redis에 모델 없음) When `run.sh recommend` Then 토큰 발급 단계에서 "학습 먼저" 안내와 함께 0이 아닌 코드로 끝난다

### 측정 (결과 기록, 기준 없음)
- [ ] Given VU 10/30/50 추천 3회 + VU 30 타일 1회 When 끝 Then 요약 JSON 4개를 커밋하고 [docs-portfolio-metrics](docs-portfolio-metrics.md) 수치표에 옮긴다
- [ ] Given `PLACE_VIRTUAL_THREADS=true`로 place 재기동 When `/actuator` 없이 로그 또는 스레드 이름 확인 Then 요청 처리 스레드가 가상 스레드다 (예: 로그의 스레드 이름 `tomcat-handler-*`/`VirtualThread`)
- [ ] Given 가상 스레드 끔/켬 × VU 30/50 When 끝 Then 요약 JSON 4개(`recommend-vt-off-*`, `recommend-vt-on-*`)를 커밋하고 비교표를 [docs-portfolio-metrics](docs-portfolio-metrics.md)에 옮긴다
- [ ] Given 추천 실행 중 When 대시보드 Then k6 처리량·p95·에러율 패널에 같은 testid 값이 보인다 (캡처)

## 비범위
- 100만 유저 규모 부하 (기획서 §9, 1주일 이후)
- 리뷰 등록(쓰기) 부하, Kafka 처리량 측정
- 열린 모델(arrival-rate)로 한계 처리량 탐색, 장시간 내구 테스트
- 추천 서비스 장애 주입 부하 (폴백은 4일차 테스트로 검증됨)
- 호스트에 k6 설치

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| k6 컨테이너, 대상 `gateway:8000` | 설치 없이 같은 명령으로 재현. macOS Docker Desktop의 호스트 포트 포워딩(:9000) 지연이 측정에 섞이지 않는다 | 호스트 k6 → `localhost:9000`: brew 설치 필요, 포트 포워딩 오버헤드 포함. gateway 우회(place 직접): 클라이언트 경로가 아님 |
| 토큰은 실행 직전 `issue_dev_token`으로 50개 | 합성 유저는 auth에 비밀번호 계정이 없어 로그인할 수 없다. 벡터가 있는 유저를 골라 `als` 경로를 잰다. 기존 스크립트를 그대로 쓴다 | k6 `setup()`에서 가입·로그인: 새 유저는 벡터가 없어 항상 `popularity`. 스크립트에 다중 `--sub` 추가: 50번 호출(약 1분)이면 충분해 auth 변경 안 함 |
| 닫힌 모델 `constant-vus` 10/30/50 | 처리량과 p95를 동시에 하나의 조건으로 기록하기 쉽다 | `ramping-arrival-rate`로 한계 탐색: 해석과 설정이 길다 |
| warmup 30초를 별도 시나리오로 두고 수치에서 뺌 | JIT·커넥션 풀·DB 버퍼 영향 제거 | 전체 구간 요약: 첫 몇 초가 p99를 흔든다 |
| 캐시 전/후 = bbox API 대 타일 API | 같은 DB 쿼리라 차이가 캐시만이고, 코드에 캐시 끄는 플래그를 만들지 않는다 | `PLACE_TILE_CACHE_ENABLED` 플래그: 측정만을 위한 설정 추가. 고유 타일만 요청(전부 MISS): Redis SET 비용이 섞여 "캐시 없음"보다 느림 |
| 요약 JSON 커밋 | README 수치의 근거를 저장소에 남긴다. 크기가 작다 | Prometheus에만: 보관 7일 후 사라짐 |
| 80/20 hot 타일 분포 | 실제 지도 트래픽은 도심에 몰린다. 적중률이 100%로 고정되지 않아 의미 있는 값이 나온다 | 균등 분포: 적중률이 실행 시간에만 좌우됨 |

### 기존 문서와 어긋남
- `place-tile-cache.md` "수치 비교는 7일차 k6": 비교 방법을 이 스펙이 정한다 (bbox API 대 타일 API). 스펙 본문 변경은 없음
- 기획서 §10 "타일 캐시 적용 전/후 응답 시간": "적용 전"을 "같은 쿼리의 비캐시 API"로 해석한다 (승인 질문 7)

## 근거가 약한 부분
- `grafana/k6` 이미지 태그: 1.x 중 2주 이상 된 태그로 고정한다. 1.x에서 `experimental-prometheus-rw` 출력 이름이 바뀌었는지 구현 시 확인
- VU 50에서 개발 PC가 먼저 포화(k6·Kong·place·recommend가 같은 CPU)할 수 있다. 그 경우 결과는 "개발 PC 기준"으로만 표기
- `issue_dev_token`을 50번 `uv run`으로 부르는 시간(약 1분 추정)
- 화면 크기 0.02° × 0.012°가 추천 후보 500개 상한에 얼마나 걸리는지 측정하지 않았다 (실데이터 14만 건이면 도심 화면은 500개를 넘을 수 있음 — 그 자체가 측정 조건)
