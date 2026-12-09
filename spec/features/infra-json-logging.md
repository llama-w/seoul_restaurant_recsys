# 공통 JSON 로그와 요청 완료 로그
- 서비스: auth, place, recommend(api, worker), gateway / 관련 일차: 7 (D7-T1)
- 상태: 승인됨 (2026-11-28)
- **전달 수단 변경 (2026-12-09)**: Kafka → Redis Streams ([infra-redis-streams-events.md](infra-redis-streams-events.md)). 이 문서의 Kafka 관련 절(어댑터, 설정, 테스트, 로그 필드)은 그 문서의 "문서 이탈" 표와 인수 조건이 우선한다. 처리 정책·스키마는 그대로
- 승인 질문: [infra-observability](infra-observability.md)의 "7일차 승인 질문" 2번

## 목적
`api.md`의 "JSON 한 줄 로그" 규약을 실제로 구현하고 모든 진입점에 요청 완료 로그를 남겨, Loki에서 `requestId` 하나로 gateway → place → recommend → worker 로그를 이어 보고 응답 시간·상태 코드를 로그로 집계할 수 있게 한다.

## 현재 (2026-11-21 코드 확인)
| 대상 | 지금 | 문제 |
|---|---|---|
| auth, recommend api | 파이썬 기본 `logging`(핸들러 설정 없음), uvicorn 기본 텍스트 access log | JSON 아님, 로그 레코드에 `requestId` 없음(예외 로그 메시지 안에만 문자열로) |
| recommend-worker | `basicConfig` 텍스트(`%(asctime)s %(levelname)s ...`) | JSON 아님. `requestId`는 메시지 문자열 안에만 |
| place | Logback 텍스트, `logging.pattern.level: "%5p [%X{requestId:-}]"` | JSON 아님. 요청 완료 로그 없음 |
| gateway | `KONG_PROXY_ACCESS_LOG=/dev/stdout` (nginx 텍스트) | JSON 아님, 응답 시간 단위·필드가 앱과 다름 |

`X-Request-Id` 생성·전달(Kong correlation-id, 각 서비스 미들웨어/필터, place → recommend 헤더, Kafka 이벤트 `requestId`)은 이미 되어 있다. 이번에는 로그 형식만 바꾼다.

## 동작

### 공통 필드 (모든 로그 줄)
| 필드 | 타입 | 값 |
|---|---|---|
| `timestamp` | string | UTC ISO 8601, 밀리초까지 (`2026-11-21T03:12:45.123Z`) |
| `level` | string | `DEBUG` \| `INFO` \| `WARN` \| `ERROR` (대문자. 파이썬 `WARNING`→`WARN`, `CRITICAL`→`ERROR`로 바꾼다) |
| `service` | string | `auth` \| `place` \| `recommend` \| `recommend-worker` \| `gateway` |
| `requestId` | string | 요청/이벤트 처리 중이면 그 값, 아니면 필드를 뺀다 (빈 문자열 금지) |
| `message` | string | 사람이 읽는 문장. 집계에 쓰는 로그는 고정 문구(아래) |
| `logger` | string | 선택. 로거 이름 |
| `error` | string | 선택. 예외가 있으면 예외 종류와 스택트레이스 (한 줄 JSON 안의 문자열, 줄바꿈은 `\n`로 이스케이프) |

- 한 줄에 JSON 객체 하나, stdout. 줄 단위로 끊기지 않게 스택트레이스도 같은 줄에 넣는다
- 추가 필드는 평탄한 camelCase 키로 붙인다. 값은 스칼라(문자열·숫자·불리언)만 쓴다: 중첩 객체와 배열을 만들지 않는다 (D7-T1 후 명확히 함)
- 도메인 로그는 아래 표의 필드 외에 진단용 필드를 더할 수 있다 (D7-T1 구현: `cause`, `eventId`, `reason`, `operation`, `tiles`, worker 독약 메시지의 `detail`·`raw`(원문 앞 200바이트) 등). 대시보드는 표의 필드만 쓴다

### 요청 완료 로그 (`message = "request completed"`)
각 HTTP 진입점(auth, place, recommend api, gateway)이 응답을 보낸 뒤 한 줄 남긴다.

| 필드 | 타입 | 값 |
|---|---|---|
| `method` | string | `GET`, `POST` ... |
| `path` | string | 쿼리스트링을 뺀 경로 (`/api/v1/places/tiles/16/55883/25378`) |
| `status` | int | 응답 상태 코드 |
| `durationMs` | number | 요청 수신부터 응답 완료까지, 소수 1자리 (gateway는 `ngx.now()` 해상도라 사실상 1ms 단위) |
| `userId` | string | 선택. `X-User-Id`가 있으면 그 값 (gateway는 주입한 값) |
| `cache` | string | 선택, place만. 응답 헤더 `X-Cache` 값(`HIT`/`MISS`/`BYPASS`) |
| `strategy` | string | 선택, place 추천만. 응답의 `strategy`(`als`/`popularity`) |

- 레벨: 5xx면 `ERROR`, 그 밖은 `INFO`
- `/health/*`, `/actuator/*`의 2xx 응답은 남기지 않는다 (compose healthcheck 5초 주기·Prometheus 수집이 요청 수를 왜곡). 2xx가 아니면 남긴다
- 요청/응답 본문, 헤더 전체, 쿼리스트링은 남기지 않는다 (아래 민감정보)

### 도메인 로그 (집계용 고정 문구)
대시보드가 쓰므로 문구와 필드를 고정한다. 기존 로그 문장을 아래 형태로 바꾼다.

| 서비스 | `message` | 레벨 | 필드 |
|---|---|---|---|
| place | `recommend rank failed` | WARN | `reason`(`connect-timeout`/`timeout`/`connect`/`io`/`invalid-body`/`status=<n>`), `requestId` |
| place | `review event publish failed` | WARN | `reviewId`, `requestId` (기존 발행 실패 로그를 이 문구로) |
| place | `tile cache unavailable` | WARN | `reason` (기존 BYPASS WARN 로그를 이 문구로) |
| recommend-worker | `review event applied` | INFO | `eventId`, `requestId`, `userId`, `inserted`(bool), `pairs`, `durationMs`(처리 시간), `lagMs`(처리 완료 시각 − `occurredAt`) |
| recommend-worker | `review event skipped` | WARN | `reason`(`poison`/`no-model`/`error`), `eventId`(있으면), `partition`, `offset` |

### 민감정보
- 남기지 않는다: `Authorization`·`Cookie` 헤더, 토큰 문자열, 비밀번호, 이메일, 요청/응답 본문, 쿼리스트링
- auth의 가입/로그인 실패 로그에도 이메일을 넣지 않는다 (필요하면 `userId`만)
- gateway의 Kong 로그 객체에서 `request.headers`, `response.headers`를 지운다 (아래)

### 서비스별 구현 방식
| 대상 | 방식 |
|---|---|
| auth, recommend api | `app/core/logging.py`: 표준 `logging.Formatter`를 상속한 JSON 포매터 + `requestId`를 `contextvars`에서 읽어 넣는 필터. uvicorn은 `--no-access-log`로 기본 access log를 끄고 `--log-config`(dictConfig JSON 파일)로 uvicorn 로거까지 같은 포매터를 쓴다. 기존 `request_id_middleware`가 contextvar를 설정하고 요청 완료 로그를 남긴다. 두 서비스에 같은 모듈을 각자 둔다 (서비스 간 공용 라이브러리를 만들지 않는다) |
| recommend-worker | 같은 `app/core/logging.py`(rc 안에서 api와 공유)를 `__main__`에서 적용(`basicConfig` 대체). 메시지마다 이벤트의 `requestId`를 contextvar에 넣고 처리 후 지운다 |
| place | Spring Boot 구조화 로그 `logging.structured.format.console: logstash` + `logging.structured.json`으로 이름 맞춤: `@timestamp`→`timestamp`, `logger_name`→`logger`, `add.service=place`, `@version`·`level_value`·`thread_name` 제외. MDC `requestId`는 최상위 키로 나온다. 요청 완료 로그는 `RequestIdFilter`(또는 같은 패키지의 새 필터)가 `chain.doFilter` 뒤에 SLF4J 키-값(`addKeyValue`)으로 남긴다. `strategy`는 `PlaceRecommendController`가 요청 속성에 넣고 필터가 읽는다 |
| gateway | `KONG_PROXY_ACCESS_LOG: "off"`(텍스트 access log 끔) + 전역 `file-log` 플러그인 `path: /dev/stdout`, `custom_fields_by_lua`로 공통 필드·요청 필드를 채우고 `request.headers`, `response.headers`를 `nil`로 지운다. `requestId`는 correlation-id가 내려보낸 응답 헤더(`kong.response.get_header("X-Request-Id")`), `durationMs`는 `latencies.request`, `userId`는 `kong.request.get_header`가 아닌 post-function이 주입한 값(서비스 요청 헤더)을 쓴다. Kong 에러 로그(stderr)는 텍스트로 둔다 |

설정 예시(place, 구현 시 키 이름 확인):
```yaml
logging:
  structured:
    format:
      console: logstash
    json:
      rename:
        "@timestamp": timestamp
        logger_name: logger
      add:
        service: place
      exclude: "@version,level_value,thread_name"
```

## 인수 조건

### 파이썬 공통 (auth, rc 각각, 단위)
- [ ] Given `INFO` 레코드와 contextvar `requestId=r-1` When 포맷 Then 한 줄 JSON이고 `timestamp`(Z로 끝나는 ISO 8601), `level=INFO`, `service`, `requestId=r-1`, `message`가 있다
- [ ] Given contextvar 없음 Then `requestId` 키가 없다
- [ ] Given `WARNING`/`CRITICAL` 레코드 Then `level`이 `WARN`/`ERROR`
- [ ] Given 예외가 붙은 레코드 Then `error`에 예외 종류와 스택이 들어가고 출력은 여전히 한 줄(`\n` 문자 없음)
- [ ] Given `extra={"durationMs": 12.3}` Then 최상위 키 `durationMs`로 나온다

### auth, recommend api (ASGI 테스트, 로그 캡처)
- [ ] Given `X-Request-Id: r-2` 요청 When 응답 Then `message="request completed"`, `method`, `path`(쿼리 없음), `status`, `durationMs`, `requestId=r-2`인 줄이 정확히 1개
- [ ] Given `X-User-Id: 1000000` (recommend `/internal/v1/rank`) Then 요청 완료 로그 `userId="1000000"`
- [ ] Given 처리 중 예외로 500 When 응답 Then 요청 완료 로그 `level=ERROR`, `status=500`, 같은 `requestId`의 `error` 포함 로그가 따로 1줄
- [ ] Given `GET /health/ready` 200 Then 요청 완료 로그가 없다
- [ ] Given auth 가입·로그인(성공, 비밀번호 틀림) When 로그 전체 Then 요청 이메일과 비밀번호 문자열이 어느 줄에도 없다
- [ ] Given 컨테이너 기동 When `docker compose logs auth recommend` Then uvicorn 기동 로그도 JSON이고 텍스트 access log 줄(`"GET /... HTTP/1.1" 200`)이 없다 (Alembic 마이그레이션 출력은 예외, 비범위)

### recommend-worker (단위)
- [ ] Given `requestId=r-3` 이벤트 처리 성공 Then `message="review event applied"`, `requestId=r-3`, `eventId`, `durationMs`, `lagMs ≥ 0`
- [ ] Given 처리 후 다음 이벤트(`requestId` 없음) Then 그 로그에 `requestId`가 없다 (contextvar가 남지 않음)
- [ ] Given 독성 메시지 Then `message="review event skipped"`, `reason=poison`, `partition`, `offset`

### place (슬라이스·단위, `OutputCaptureExtension`)
- [ ] Given `GET /api/v1/places?bbox=...` + `X-Request-Id: r-4` Then 출력 줄이 JSON으로 파싱되고 `timestamp`, `level`, `service=place`, `requestId=r-4`, `message="request completed"`, `method=GET`, `path=/api/v1/places`, `status=200`, `durationMs`
- [ ] Given 타일 조회 Then 요청 완료 로그 `cache`가 응답 `X-Cache`와 같다
- [ ] Given 추천 조회 Then 요청 완료 로그 `strategy`가 응답 `strategy`와 같다
- [ ] Given recommend 연결 실패 폴백 Then `message="recommend rank failed"`, `reason=connect`(또는 타임아웃 사유), 같은 `requestId`
- [ ] Given 요청 완료 로그 When 키 목록 Then `@timestamp`, `@version`, `level_value`가 없다
- [ ] Given `X-User-Id` 헤더 Then `userId`가 있고, `Authorization` 헤더 값은 어느 줄에도 없다

### gateway (Docker, `gateway/smoke.sh`에 추가)
- [ ] Given 토큰을 붙인 `GET :9000/api/v1/places/recommend?bbox=...` When gateway 로그 마지막 줄 Then JSON이고 `service=gateway`, `message="request completed"`, `requestId`(응답 헤더 `X-Request-Id`와 같음), `method`, `path`, `status`, `durationMs`, `userId`
- [ ] Given 같은 요청 Then gateway 로그에 `authorization`과 토큰 문자열이 없다
- [ ] Given 같은 요청의 `requestId` When `docker compose logs gateway place recommend | grep <requestId>` Then 세 서비스 모두에서 1줄 이상 나온다

### worker까지 (`infra/e2e/review_changes_recommend.sh`에 추가)
- [ ] Given 리뷰 등록 응답의 `X-Request-Id` When worker 로그 Then 같은 `requestId`의 `review event applied`가 1줄

## 비범위
- 로그 수집·대시보드 ([infra-observability](infra-observability.md))
- postgres, redis, kafka 컨테이너 로그 형식 (텍스트 그대로 수집만)
- Alembic 마이그레이션 출력 형식 (기동 시 몇 줄, 텍스트로 둔다)
- 분산 추적(OpenTelemetry), trace/span id
- 로그 샘플링, 레벨 런타임 변경

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 공통 필드는 `api.md` 이름(`requestId`, `message`), 요청 필드는 평탄한 camelCase(`method`, `path`, `status`, `durationMs`) | 프로젝트 규약이 이미 `requestId`·`message`를 정했다. 중첩 키(`req.url`)는 Spring logstash 형식과 파이썬 표준 포매터에서 따로 만들어야 하고, 평탄 키는 세 언어와 Kong에서 같은 방식으로 붙는다. 볼트 템플릿 쿼리는 생성기의 필드 이름 설정만 바꾸면 된다 ([infra-observability](infra-observability.md)) | pino식(`reqId`, `msg`, `req.url`, `res.statusCode`, `responseTime`): 템플릿 수정은 0에 가깝지만 `api.md`와 이름이 둘이 되고, 서비스마다 중첩 객체를 만들어야 한다 (개발자 제안) |
| 파이썬은 표준 `logging` + 직접 쓴 JSON 포매터 (약 40줄) | 의존성 추가 없음, 서드파티 로거(uvicorn, aiokafka)까지 같은 핸들러로 들어온다 | structlog: 표준 logging 연동 설정이 따로 필요하고 이 범위엔 과함. `python-json-logger`: 의존성 추가 대비 이득이 작음 |
| uvicorn access log 끄고 미들웨어가 요청 완료 로그 | uvicorn access log는 `requestId`·`durationMs`가 없고 형식을 못 맞춘다 | uvicorn access log 포맷 변경: 응답 시간 필드가 없다 |
| place는 Spring Boot 구조화 로그(logstash) + 이름 변경 설정 | 설정만으로 JSON, MDC 자동 포함. Boot 3.4부터 있는 기능이라 4.1에서 쓸 수 있다 | `logstash-logback-encoder` 의존성, 커스텀 `StructuredLogFormatter` 클래스: 설정으로 안 되는 경우의 대안으로만 둔다 |
| Kong은 `file-log` → `/dev/stdout` + `custom_fields_by_lua` | 응답 시간(ms)·주입한 `X-User-Id`를 Lua로 꺼낼 수 있고 헤더 객체를 지워 토큰 노출을 막는다. `KONG_UNTRUSTED_LUA=on`은 이미 켜져 있다 | nginx `log_format escape=json`: `$request_time`이 초 단위라 `durationMs`를 못 만들고 주입 헤더를 못 읽는다 |
| 헬스체크·Actuator 2xx는 요청 로그 제외 | 5초 주기 healthcheck가 auth·recommend 요청 수의 대부분이 되어 RPS·p95를 왜곡 | 전부 남기고 쿼리에서 제외: 모든 패널 쿼리에 조건이 붙고 저장량만 늘어남 |
| 쿼리스트링은 남기지 않음 | bbox는 디버깅에 쓸모 있지만 클라이언트가 `?jwt=`처럼 비밀값을 붙일 수 있다(Kong은 무시하지만 로그엔 남음). 경로로 충분 | 쿼리 전체 기록, 허용 목록 기록: 이번 범위엔 과함 |

### 기존 문서와 어긋남
- `spec/convention/api.md` 로그 절: 필수 필드만 있다. 위 "요청 완료 로그" 필드, `level` 값 집합, `requestId` 없을 때 키 생략, 헬스체크 제외, 민감정보 목록을 추가해야 한다 (팀장 수정)
- `spec/features/gateway-kong.md`: `KONG_PROXY_ACCESS_LOG=/dev/stdout`(텍스트) → `off` + 전역 `file-log`로 바뀐다

## 근거가 약한 부분
- Spring Boot 4.1 `logging.structured.json.rename/add/exclude` 키 이름과 logstash 형식이 SLF4J 키-값 쌍을 최상위 필드로 내는지: 구현 첫 단계에서 확인. 안 되면 커스텀 `StructuredLogFormatter`
- logstash 형식의 시각이 `Z`로 끝나는지 `+00:00`인지 (컨테이너 TZ=UTC 전제). 둘 다 ISO 8601이라 허용하되 테스트는 파싱 가능 여부로 검사
- Kong `custom_fields_by_lua`에서 `request.headers`를 `nil`로 지우는 것과 log 단계에서 `kong.response.get_header("X-Request-Id")`가 correlation-id 값을 돌려주는지: Kong 3.9 문서·실측으로 확인
- `kong.service.request` 헤더(post-function이 넣은 `X-User-Id`)를 log 단계에서 읽는 API: `ngx.var.upstream_http_*`가 아닌 요청 헤더 쪽이라 `ngx.req.get_headers()["X-User-Id"]`가 될 수 있음. 구현 시 확인
