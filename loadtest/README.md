# loadtest (k6)

추천 API 처리량·p95와 타일 캐시 전/후를 재는 k6 스크립트. 설계는 [spec/features/infra-loadtest-k6.md](../spec/features/infra-loadtest-k6.md).

## 실행
전제: `--profile app --profile obs` 기동, 음식점·합성 유저 적재, 학습 완료 (루트 README "처음부터 추천 호출까지").

```bash
sh loadtest/run.sh recommend 30            # 추천, VU 30 (warmup 30초 + measure 2분)
sh loadtest/run.sh tiles 30                # bbox API(before) 2분 → 타일 API(after) 2분
sh loadtest/run.sh recommend 30 vt-on      # testid 에 표시를 붙인다: recommend-vt-on-MMDD-HHMM
```
- k6는 compose `loadtest` profile 컨테이너(`grafana/k6`)로 돌고 대상은 `http://gateway:8000`이다. 호스트에 k6를 설치하지 않는다
- `recommend`는 실행마다 `issue_tokens.sh`가 토큰 50개를 `loadtest/.tokens.json`(gitignore, TTL 15분)에 새로 쓴다. 학습 전이면 "학습 먼저" 안내와 함께 1로 끝난다
- `tiles`는 시작 전에 Redis `place:tile:v1:*`를 지운다
- 종료 코드 99는 임계값(에러율 1% 미만, 체크 99% 초과) 실패 표시다. 실행은 끝까지 간다
- 긴 측정은 잠자기 방지: `caffeinate -dis sh loadtest/run.sh ...` (macOS)

## 결과
- 요약: `loadtest/results/<testid>.json` (커밋). 단위 ms(소수 2자리), 비율 0~1(소수 5자리). `measure`는 warmup을 뺀 구간
- 같은 testid가 Prometheus에도 있다. Grafana `tastile` 대시보드의 `k6 실행` 변수로 골라 처리량·p95·에러율·VU를 본다 (Prometheus 보관 7일)

## 측정 조건 기록
`run.sh`가 실행 시점 값을 요약 JSON `conditions`에 넣는다.

| 키 | 출처 |
|---|---|
| `gitSha` | `git rev-parse --short HEAD` |
| `kongWorkers` | gateway 컨테이너의 nginx worker 수 |
| `restaurants` | place DB `restaurant`의 활성 행 수 |
| `modelRunId` | Redis `rc:model:current` |
| `dockerCpus`, `dockerMemGiB` | `docker info` (k6와 서비스가 같은 VM을 나눠 쓴다: `sameVmAsServices`) |
| `placeVirtualThreads` | place 컨테이너의 `PLACE_VIRTUAL_THREADS` |
| `hikariMaxPool` | place가 풀 크기를 정하지 않아 Spring Boot 기본 10 |

같은 조건끼리만 비교한다. 날짜가 다른 실행은 같은 조건이어도 PC 상태에 따라 처리량이 20% 가까이 달라졌다 (VU 30, 11월 28일 909 rps 대 12월 3일 722 rps). 비교할 실행은 같은 세션에서 이어서 돈다.

## 가상 스레드 끔/켬
```bash
PLACE_VIRTUAL_THREADS=true docker compose --env-file .env.dev --profile app up -d --no-deps place
sh loadtest/run.sh recommend 30 vt-on
docker compose --env-file .env.dev --profile app up -d --no-deps place   # 기본값(끔)으로 되돌림
```
요청 스레드 확인: place 로그는 `thread_name`을 뺀다. 확인할 때만 compose 오버라이드로 `LOGGING_STRUCTURED_JSON_EXCLUDE=@timestamp,@version,level_value,tags`를 주고 띄우면 `request completed` 줄의 `thread_name`이 끔 `http-nio-8080-exec-N`, 켬 `tomcat-handler-N`(가상 스레드)으로 나온다. 측정은 오버라이드 없이 한다.

## 순수 함수 테스트
```bash
node loadtest/lib/screens_test.js     # 화면 bbox, 타일 번호, hot 타일 분포
node loadtest/lib/summary_test.js     # 요약 JSON 반올림 (비율은 소수 5자리)
sh loadtest/run_test.sh               # run.sh 인자 검증 (가짜 docker, VU 가 1 이상의 정수가 아니면 exit 2)
```
