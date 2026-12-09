# 관측 스택: Loki 로그 + Prometheus 지표 + Grafana 대시보드
- 서비스: infra (compose), gateway, place / 관련 일차: 7 (D7-T2, 선택 D7-T6)
- 상태: 승인됨 (2026-11-28)
- 선행: [infra-json-logging](infra-json-logging.md) (D7-T1)

## 목적
기획서 7일차 완료 기준 중 두 가지, "`requestId`로 서비스 간 로그 검색"과 "k6 부하 중 p95/처리량/에러율/캐시 적중률을 대시보드에서 확인"을 Grafana 대시보드 하나로 충족한다. 볼트의 Grafana·Loki 템플릿(`90 첨부/grafana-loki-template/`)을 복사해 재사용한다.

## 7일차 범위와 순서 (추천)
하루에 다 들어가지 않을 수 있다. 완료 기준(수치 + `requestId` 검색 + 대시보드)에 걸린 것부터 한다.

| 순서 | 태스크 | 스펙 | 완료 기준과의 관계 | 밀리면 |
|---|---|---|---|---|
| 1 | D7-T1 JSON 로그 + 요청 완료 로그 | [infra-json-logging](infra-json-logging.md) | `requestId` 검색, 로그 기반 지표의 전제 | 빼지 않음 |
| 2 | D7-T2 관측 스택 + 대시보드 (이 문서) | 이 문서 | 대시보드, `requestId` 검색 | 빼지 않음 |
| 3 | D7-T3 k6 부하 테스트 | [infra-loadtest-k6](infra-loadtest-k6.md) | 처리량/응답시간 수치, 부하 중 대시보드 | 빼지 않음 |
| 4 | D7-T5 README·수치 정리 | [docs-portfolio-metrics](docs-portfolio-metrics.md) | 수치 확보 | 빼지 않음 (인덱스 전/후는 밀 수 있음) |
| 5 | D7-T4 지도 페이지 | [web-map-page](web-map-page.md) | 완료 기준 밖 (작업 목록에는 있음) | 8일차로 |
| 6 | D7-T6 앱 지표 수집 (place Actuator JVM, Kong prometheus, 컨테이너 메모리) | 이 문서 "선택" 절 | 완료 기준 밖 (메모리 관찰용) | 먼저 뺀다 |

T1 → T2 → T3은 순서 의존이 있다(T3의 대시보드 확인에 T2가 필요). T4는 T1 이후 아무 때나 병렬 가능.

## 동작

### 구성 (compose `obs` profile)
| 서비스 | 이미지 | 역할 | 호스트 포트 |
|---|---|---|---|
| loki | `grafana/loki:3.3.2` | 로그 저장 (보관 7일) | 없음 |
| alloy | `grafana/alloy:v1.5.1` | Docker 소켓으로 이 compose 프로젝트 컨테이너 로그를 읽어 Loki로 | `127.0.0.1:12345` (상태 화면) |
| prometheus | `prom/prometheus:v3.1.0` | k6 결과 수신(remote write), (선택) 스크레이프. 보관 7일 | `127.0.0.1:9090` |
| grafana | `grafana/grafana:11.4.0` | 대시보드. 익명 Admin, 로그인 폼 없음 | `127.0.0.1:3000` |

- 버전은 볼트 템플릿에서 함께 동작이 확인된 조합을 그대로 쓴다
- 기동: `docker compose --env-file .env.dev --profile app --profile obs up -d`. `obs`만 띄워도 동작한다(로그가 없을 뿐)
- 파일 위치: `infra/observability/` 아래 `loki/config.yaml`, `alloy/config.alloy`, `prometheus/prometheus.yml`, `grafana/provisioning/{datasources,dashboards}/`, `grafana/dashboards/tastile.json`, `gen_dashboard.py`, `README.md`
- 템플릿에서 가져오지 않는 것: `collect-logs.sh`, `.env.example`(SSH/kubectl 수집용), `docker-compose.monitoring.yml`(루트 compose에 합친다)

### 로그 수집 (Alloy)
- `discovery.docker`(`/var/run/docker.sock` 읽기 전용 마운트) → `discovery.relabel`로 compose 프로젝트 라벨(`com.docker.compose.project`)이 이 프로젝트인 컨테이너만, `com.docker.compose.service`를 `app` 라벨로 → `loki.source.docker` → `loki.write`
- Loki는 healthcheck(`/ready`)를 두고 Alloy는 `depends_on: loki(service_healthy)`로 기동한다 (기동 직후 500 재시도 경고 방지, D7-T3)
- Loki 라벨은 `env="local"`, `app=<compose 서비스명>` 두 개만 둔다 (카디널리티). `level`, `requestId` 같은 값은 라벨로 올리지 않고 쿼리에서 `| json`으로 꺼낸다
- 제외: `loki`, `alloy`, `prometheus`, `grafana`, `k6` 자기 로그
- 시각은 Docker가 붙인 수신 시각을 쓴다 (템플릿의 "앞에 붙은 RFC3339 시각" 처리는 파일 수집용이라 뺀다)

### 대시보드 (`gen_dashboard.py` 재사용)
템플릿 생성기를 복사해 맨 위 설정 블록을 바꾸고, 필드 이름을 설정으로 뺀다 (템플릿은 pino 필드를 쿼리 문자열에 박아 두었다).

```python
TITLE = "Tastile 로그 · 지표"
UID = "tastile"
ENVS = ["local"]
APPS = {"gateway": ..., "auth": ..., "place": ..., "recommend": ..., "recommend-worker": ...}  # 고정 색
GATEWAY = "gateway"
STREAM_PATHS = []
FIELDS = {"msg": "message", "reqId": "requestId", "url": "path", "method": "method",
          "status": "status", "duration": "durationMs", "user": "userId"}
DONE_MSG = "request completed"
LEVELS = {"error": "ERROR", "warn": "WARN"}
```

대시보드 하나, 줄 순서:
1. **k6 부하 (Prometheus)**: 처리량(`k6_http_reqs_total` 초당), p95/p99(`k6_http_req_duration_p95`), 에러율(`k6_http_req_failed_rate`), VU 수, 엔드포인트별 p95(`endpoint` 태그). 변수 `testid`로 실행을 고른다
2. **한눈에 (로그)**: 요청 수, 5xx, 4xx, p95 — 템플릿 그대로 (서비스별)
3. **도메인 (로그)**: 타일 캐시 적중률(`cache` 필드 HIT / 전체, 시계열 + 기간 값), 추천 전략 비율(`strategy` als/popularity), 추천 폴백 횟수(`recommend rank failed` 분당, `reason`별), worker 처리량(`review event applied` 분당)과 처리 지연 p95(`lagMs`)
4. **요청 (로그)**: 분당 요청 수, 상태 코드, p95 — 템플릿 그대로
5. **경로별 (로그)**: 느린 경로·에러 많은 경로 Top 15 — 템플릿 그대로. 숫자 id를 `:id`로 묶어 타일 경로가 `/api/v1/places/tiles/:id/:id/:id` 한 줄로 모인다
6. **에러 · 느린 요청 로그**, 7. **로그 · 요청 추적**(`요청 id` 칸에 `requestId`를 넣으면 gateway·place·recommend·worker 로그를 같이 본다) — 템플릿 그대로
8. (선택, D7-T6) **메모리**: JVM 힙(place), 컨테이너 메모리

템플릿에서 빼는 패널: 힙 사용률·RSS(pino `memory` 로그 전제), 앱 기동 횟수(Nest 기동 문구 전제), 큰 요청/응답 Top(`contentLength` 필드 없음), IP·사용자 Top(로컬이라 의미 없음), 끝나지 않은 요청(시작 로그 없음).

- 생성 결과 `grafana/dashboards/tastile.json`을 커밋하고, Grafana 프로비저닝(`allowUiUpdates`)으로 읽는다. 화면에서 고친 내용은 생성기에 반영해 다시 만든다 (템플릿 규칙)
- 생성기는 표준 라이브러리만 쓰고 `python3 infra/observability/gen_dashboard.py <출력>`로 돈다

### 선택: 앱 지표 수집 (D7-T6, 밀리면 먼저 뺀다)
| 대상 | 방식 | 보는 것 |
|---|---|---|
| place | `spring-boot-starter-actuator` + `micrometer-registry-prometheus`, `management.endpoints.web.exposure.include=prometheus`, 같은 포트 8080 (gateway 라우트 `/api/v1/places`만 노출되므로 외부 비공개) | JVM 힙·GC, `http_server_requests` |
| gateway | Kong `prometheus` 플러그인(전역), 기존 status listen `:8100/metrics` | Kong 기준 서비스별 요청·지연 (로그 기반과 교차 확인) |
| 컨테이너 메모리 | Alloy 내장 `prometheus.exporter.cadvisor` → `prometheus.remote_write` | auth·recommend·worker·kafka·postgres·redis·Kong 메모리 |

파이썬 서비스에는 지표 라이브러리(prometheus-fastapi-instrumentator 등)를 넣지 않는다. RED 지표는 요청 완료 로그로 계산하고, 메모리는 컨테이너 단위로 본다.

### Kong 워커 수
- `KONG_NGINX_WORKER_PROCESSES: "2"`를 gateway에 넣는다. 6일차 측정에서 Kong이 1.03GiB로 가장 컸고(기본값 auto = CPU 코어 수 추정), 관측 스택이 0.5~1GB를 더 쓴다
- k6 측정 전에 적용하고, 측정 조건(워커 2)을 결과와 함께 기록한다

## 인수 조건

### 생성기 (단위, Docker 불필요)
- [ ] Given `gen_dashboard.py` When 실행 Then 유효한 JSON이고 모든 패널의 데이터소스 uid가 `loki` 또는 `prometheus`
- [ ] Given 생성 결과 When 커밋된 `tastile.json`과 비교 Then 같다 (생성기와 결과가 어긋나지 않음)
- [ ] Given 생성 결과 When Loki 쿼리 문자열 전체 Then `reqId`, `res_statusCode`, `responseTime`, `req_url`, `"msg"` 같은 pino 필드 이름이 없다
- [ ] Given 생성 결과 Then 패널 제목에 "타일 캐시 적중률", "추천 전략 비율", "추천 폴백", "worker 처리", "k6 p95", "k6 처리량", "k6 에러율"이 있다

### 스택 (Docker, `infra/observability/smoke.sh`)
- [ ] Given `--profile app --profile obs` 기동 When 30초 대기 Then Grafana `/api/health` 200, Loki `/ready` 200, Prometheus `/-/ready` 200 (Loki는 호스트 포트가 없어 Grafana 데이터소스 프록시 `/api/datasources/proxy/uid/loki/ready`로 확인. Alloy 이미지에 HTTP 도구가 없음, D7-T2)
- [ ] Given Grafana When `/api/dashboards/uid/tastile` Then 200, `/api/datasources` 에 uid `loki`, `prometheus`
- [ ] Given gateway로 요청 1건(응답 `X-Request-Id=R`) When Loki 쿼리 `{env="local"} |= "R"` (최대 15초 재시도) Then `app` 라벨 `gateway`, `place`가 모두 나온다
- [ ] Given 같은 R When `{env="local", app="place"} | json | requestId="R" | message="request completed"` Then 1줄, `status`가 숫자로 파싱
- [ ] Given Loki 라벨 목록 `/loki/api/v1/labels` Then `env`, `app` 외의 사용자 라벨이 없다 (`service_name`, 부하 중 자동 샤딩 라벨 `__stream_shard__` 등 Loki 자동 라벨은 허용, D7-T3)
- [ ] Given `obs` 기동 When `docker compose ps` Then `loki`, `prometheus`, `grafana`가 `127.0.0.1`에만 바인딩(또는 호스트 포트 없음)

### 요청 추적 (수동, 결과를 PR에 캡처)
- [ ] Given 리뷰 등록 1건 When 대시보드 `요청 id`에 응답의 `X-Request-Id` Then gateway, place, recommend-worker 로그가 한 패널에 나온다 (추천 호출이면 recommend도)

### 부하 중 확인 (D7-T3 실행 중, 수동 캡처)
- [ ] Given k6 `recommend`·`tiles` 실행 중 When 대시보드(최근 15분) Then k6 처리량·p95·에러율과 타일 캐시 적중률 패널에 값이 있다

### Kong 워커
- [ ] Given gateway 기동 When `docker compose exec gateway sh -c 'ps -o args | grep -c "nginx: worker"'` (또는 동등) Then 2
- [ ] Given 전체 + obs 기동 후 k6 1회 When `docker stats --no-stream` Then 컨테이너별 메모리를 PR 본문에 기록 (기준 없음, 기록만)

### 선택 (D7-T6)
- [ ] Given place Actuator When `GET :8080/actuator/prometheus` Then `jvm_memory_used_bytes` 포함, `GET :9000/actuator/prometheus` 는 404 (gateway 미노출)
- [ ] Given Prometheus `/api/v1/targets` Then `place`, `gateway` 대상이 `up`
- [ ] Given 컨테이너 메모리 지표 Then `place`, `kafka`, `gateway` 시계열이 있다 (Docker Desktop에서 cAdvisor가 안 되면 이 항목은 실패로 남기고 패널을 뺀다)

## 비범위
- 분산 추적(OpenTelemetry/Tempo) — 기획서 §9 결정, 1주일 이후
- 알림(Alertmanager, Grafana alert)
- 파이썬 서비스 Prometheus 계측
- Kafka 컨슈머 랙 exporter (worker `lagMs` 로그로 대신)
- 운영 배포(k8s) 수집 구성, 템플릿의 SSH/kubectl 수집기
- 로그 보관 정책 튜닝 (7일 고정)

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 별도 `obs` profile | 개발 PC 메모리. 6일차 `app`만으로 Kong 1.03GiB·place 501MiB·kafka 300~350MiB. 관측 스택은 측정·디버깅 때만 켠다 | `app`에 포함: 매 기동마다 0.5~1GB 추가. 별도 compose 파일: 네트워크를 따로 연결해야 하고 명령이 둘이 됨 |
| Alloy `loki.source.docker` | 로컬 compose라 Docker 소켓으로 바로 읽는다 | 템플릿의 `collect-logs.sh`(SSH/kubectl → 파일): 원격 서버용. Docker `loki` 로깅 드라이버: 플러그인 설치가 필요하고 Loki가 죽으면 컨테이너 로그 쓰기가 막힐 수 있다 |
| Loki 라벨은 `env`, `app`만 | `requestId`·`path`를 라벨로 올리면 스트림이 폭증한다 | `level`, `service` 라벨화: 이득이 작음 |
| 앱 RED 지표는 로그(Loki)에서 계산 | 요청 완료 로그 하나로 4개 서비스 + Kong을 같은 쿼리로 본다. 파이썬 계측 의존성과 경로 템플릿 라벨 카디널리티 관리가 필요 없다 | 서비스마다 Prometheus 계측(instrumentator, Micrometer): 하루 범위를 넘고, 경로 라벨을 라우트 템플릿으로 묶는 작업이 언어마다 필요 |
| 부하 지표(p95/처리량/에러율)는 k6 → Prometheus remote write | 클라이언트 관점 수치가 포트폴리오 수치와 같은 출처가 된다. 템플릿과 같은 방식 | k6 결과를 로그로만: 실시간 패널이 없다 |
| 타일 캐시 적중률은 place 요청 완료 로그의 `cache` 필드 | 서버 기준 값이고 k6 밖(지도 페이지) 트래픽도 포함 | Micrometer 카운터: D7-T6에 묶여 밀리면 완료 기준을 못 맞춘다 |
| 템플릿 버전(Loki 3.3.2, Alloy 1.5.1, Prometheus 3.1.0, Grafana 11.4.0) 고정 | 같이 동작이 확인된 조합, 대시보드 JSON `schemaVersion 39`와 맞음 | 최신 버전: 설정 문법(Alloy) 변경 위험을 하루 안에 확인하기 어렵다 |
| Kong 워커 2개 이번에 적용 | 메모리 절감, 측정 전에 바꿔야 측정 조건이 한 번만 바뀐다 | 이후로 미룸: 관측 스택과 합쳐 메모리 부담. auto 유지: 처리량은 조금 높을 수 있으나 개발 PC에서 의미가 작다 |

### 기존 문서와 어긋남
- 기획서 §3.2 리포 구조에 `infra/observability/`가 없다 (추가 필요, 팀장)
- `gateway-kong.md`: Kong 워커 수, `file-log`(D7-T1), (선택) `prometheus` 플러그인 추가
- Grafana 익명 Admin은 `127.0.0.1` 바인딩 전제의 로컬 전용 설정이다. 다른 환경에 그대로 쓰지 않는다 (README에 적는다)

## 근거가 약한 부분
- Docker Desktop(macOS)에서 Alloy `discovery.docker`/`loki.source.docker`가 `/var/run/docker.sock`으로 동작하는지는 확인하지 않았다 (일반적으로 동작). Docker 소켓 마운트는 읽기 전용이어도 Docker API 전체 권한이라 로컬 전용
- Alloy 내장 cAdvisor exporter가 Docker Desktop VM에서 컨테이너별 메모리를 내는지 불확실 (그래서 선택 태스크로 분리)
- 관측 스택 메모리 0.5~1GB는 추정치. 실측은 인수 조건의 `docker stats` 기록으로 대신
- k6 remote write 지표 이름(`k6_http_req_duration_p95` 등)은 `K6_PROMETHEUS_RW_TREND_STATS` 설정과 k6 버전에 따라 달라진다. D7-T3에서 실제 이름을 확인해 생성기에 반영

## 7일차 승인 질문 (공통 번호, 다섯 스펙 공통)
> 2026-11-28 사용자 승인: 1~9 모두 아래 추천안대로.

1. **범위·순서**: T1 로그 → T2 관측 → T3 k6 → T5 수치 → T4 지도 → T6 앱 지표. 밀리면 T6, T4 순으로 8일차로 넘긴다
2. **로그 필드**: `api.md` 공통 필드(`requestId`, `message`) + 평탄한 요청 필드(`method`, `path`, `status`, `durationMs`, `userId`). pino식 이름(개발자 제안)은 쓰지 않고 템플릿 생성기의 필드 이름을 설정으로 바꾼다. `api.md` 로그 절 보강
3. **관측 스택 배치**: 별도 `obs` profile, 템플릿 버전 그대로, Grafana 익명 Admin(127.0.0.1만)
4. **앱 지표**: 요청 지표(RED)는 로그에서 계산하고 파이썬 Prometheus 계측은 넣지 않는다. place Actuator·Kong prometheus·컨테이너 메모리는 선택 태스크(T6)
5. **Kong 워커 2개**를 이번에 적용 (k6 측정 전)
6. **k6 실행**: compose `loadtest` profile의 k6 컨테이너에서 gateway 내부 주소(`gateway:8000`)로, 결과 요약 JSON을 `loadtest/results/`에 커밋 ([infra-loadtest-k6](infra-loadtest-k6.md))
7. **캐시 전/후 비교 방법**: 코드 변경 없이 "같은 영역의 bbox API(캐시 없음, 같은 쿼리)" 대 "타일 API(캐시)"로 비교. 캐시 끄는 설정 플래그는 만들지 않는다
8. **지도 페이지**: `web` nginx 컨테이너를 Kong `/map` 라우트 뒤에 두어 같은 출처(CORS 불필요). VWorld 키는 `.env.dev`의 `VWORLD_API_KEY`를 기동 시 주입, 없으면 OSM 배경. 로그인은 로그인 폼 + 개발 토큰 붙여넣기 ([web-map-page](web-map-page.md))
9. **bbox 인덱스 전/후 수치**: 인덱스를 지우지 않고 세션 설정(`enable_indexscan`·`enable_bitmapscan` off)으로 `EXPLAIN ANALYZE` 비교 ([docs-portfolio-metrics](docs-portfolio-metrics.md))
10. **place 가상 스레드 끔/켬 비교** (2026-11-28 사용자 승인): 환경변수로 켜고 끄며 같은 k6 추천 시나리오(VU 30/50)로 측정. 기본값 변경은 측정 후 결정 ([infra-loadtest-k6](infra-loadtest-k6.md))
