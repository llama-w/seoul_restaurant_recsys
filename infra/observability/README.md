# 관측 스택 (obs profile)

Loki(로그) + Alloy(수집) + Prometheus(k6 지표) + Grafana(대시보드 `tastile`). 설계는 [spec/features/infra-observability.md](../../spec/features/infra-observability.md), 로그 필드는 [spec/features/infra-json-logging.md](../../spec/features/infra-json-logging.md). 볼트의 Grafana·Loki 템플릿을 복사해 이 프로젝트 로그 형식에 맞췄다.

```bash
docker compose --env-file .env.dev --profile app --profile obs up -d --wait
sh infra/observability/smoke.sh          # 상태, requestId 검색, 라벨, 바인딩 확인 (기동 후 30초쯤 뒤)
open http://127.0.0.1:3000/d/tastile     # 대시보드 (로그인 없음)
```

| 서비스 | 이미지 | 호스트 포트 | 비고 |
|---|---|---|---|
| loki | `grafana/loki:3.3.2` | 없음 | 보관 7일. 쿼리는 Grafana 데이터소스 프록시(`/api/datasources/proxy/uid/loki/...`)로 |
| alloy | `grafana/alloy:v1.5.1` | `127.0.0.1:12345` | 수집 상태 화면 |
| prometheus | `prom/prometheus:v3.1.0` | `127.0.0.1:9090` | k6 remote write 수신, 보관 7일 |
| grafana | `grafana/grafana:11.4.0` | `127.0.0.1:3000` | 익명 Admin, 로그인 폼 없음 |

- **로컬 전용**: Grafana 익명 Admin과 Alloy의 Docker 소켓 마운트(읽기 전용이어도 Docker API 전체 권한)는 `127.0.0.1` 바인딩·개발 PC 전제다. 다른 환경에 그대로 쓰지 않는다
- **Docker 소켓**: Alloy는 `/var/run/docker.sock:/var/run/docker.sock:ro`를 마운트한다. OrbStack(2026-11 확인)과 Docker Desktop은 호스트에 `/var/run/docker.sock` 링크가 없어도 이 마운트를 VM의 Docker 소켓으로 연결하므로 그대로 동작한다. 호스트에서 Testcontainers 등이 소켓을 못 찾으면 `DOCKER_HOST=unix://$HOME/.orbstack/run/docker.sock`(OrbStack)을 쓴다
- **수집 대상**: 이 compose 프로젝트(`COMPOSE_PROJECT_NAME`, 기본 `seoul_restaurant_recsys`)의 컨테이너 중 관측 스택·k6를 뺀 전부. 라벨은 `env="local"`, `app=<compose 서비스명>`만 두고 `level`·`requestId`는 쿼리에서 `| json`으로 꺼낸다
- 처음 켤 때 오래 떠 있던 컨테이너(postgres 등)의 지난 로그 일부는 Loki가 `entry too far behind`로 거부한다(Alloy 로그에 한 번 ERROR). 그 뒤 로그는 정상 수집된다
- **대시보드 수정**: `gen_dashboard.py`(표준 라이브러리만)를 고치고 `python3 infra/observability/gen_dashboard.py infra/observability/grafana/dashboards/tastile.json`으로 다시 만든다. Grafana 화면에서 고친 내용은 파일에 남지 않는다. 검사: `python3 -m unittest infra/observability/test_gen_dashboard.py`
- **요청 추적**: 대시보드 위쪽 `요청 id` 칸에 응답 헤더 `X-Request-Id` 값을 넣으면 맨 아래 로그 패널에 gateway·place·recommend·recommend-worker 줄이 함께 나온다
- k6 줄(처리량·p95·에러율·VU)은 k6를 `--profile loadtest`로 돌린 뒤 채워진다 (`testid` 변수로 실행 선택)
