# 운영 전 안정성 기본값 (Redis 영속, 호스트 바인딩, 로그 로테이션)

- 서비스: infra (docker-compose.yml) / 관련 일차: 9일차, 출시 트랙 R2 전 준비 (반나절)
- 상태: 승인됨 (2026-12-08, 승인 질문 1~4 모두 추천안)
- 작성: 2026-12-08 (기획자)
- 선행: [infra-compose-fullstack.md](infra-compose-fullstack.md), [recommend-als-training.md](recommend-als-training.md) (Redis 키 계약), [infra-observability.md](infra-observability.md)
- 후행: [infra-deploy-vm.md](infra-deploy-vm.md) (운영 compose override가 이 문서의 기본값 위에 얹힌다)

## 외부에 보이는 변경 목록
- API·계약(`contracts/`)·응답 필드·상태코드·에러코드: **없음**
- 개발 환경에서 달라지는 것: postgres(5432)·redis(6379)가 같은 PC(`127.0.0.1`)에서만 열린다. 다른 PC(LAN)에서 DB 클라이언트로 붙던 사용법은 막힌다. 호스트에서 도는 `data/` 도구·`uv run pytest`·DBeaver(같은 PC)는 그대로 동작한다

## 목적
컨테이너를 다시 만들어도 학습 모델이 남고, DB·캐시가 외부에 열리지 않고, 로그가 디스크를 채우지 않게 한다. 운영 배포(`infra-deploy-vm.md`)가 이 기본값을 그대로 물려받는다.

## 현재 상태 (2026-12-08 `docker-compose.yml` 기준)
| 항목 | 현재 | 문제 |
|---|---|---|
| redis 데이터 | 볼륨 선언 없음. `redis:7-alpine` 이미지의 `VOLUME /data` 때문에 **익명 볼륨**이 생기고, 설정 파일이 없어 기본 RDB 스냅샷 규칙만 있다 | `docker compose down` → `up`(또는 `rm` 후 `up`)이면 새 익명 볼륨이 붙어 `rc:model:*`가 사라진다. 다음 학습 전까지 모든 유저가 `popularity`. RDB 규칙상 마지막 스냅샷 이후 쓰기(worker fold-in)도 잃는다 |
| postgres 포트 | `"5432:5432"` (모든 인터페이스) | 같은 네트워크의 누구나 `postgres/postgres`로 붙을 수 있다 |
| redis 포트 | `"6379:6379"` (모든 인터페이스, 비밀번호 없음) | 같은 네트워크의 누구나 모델 키를 지우거나 바꿀 수 있다 |
| 로그 | 드라이버 기본값(`json-file`, 로테이션 없음) | 컨테이너가 오래 돌면 로그 파일이 무한히 커진다. JSON 요청 로그(7일차)라 운영에서 특히 빠르다 |
| 재시작 정책 | worker·obs 스택만 `unless-stopped` | 개발 compose에는 일부러 넣지 않음 ([infra-compose-fullstack.md](infra-compose-fullstack.md) 결정). 이 문서에서도 바꾸지 않는다 (아래 결정 3) |

나머지 포트(auth 8000, recommend 8001, place 8080, Kafka 9094, Alloy 12345, Prometheus 9090, Grafana 3000)는 이미 `127.0.0.1`이다. gateway 9000만 의도적으로 모든 인터페이스다 (아래 비범위).

## 동작

### 1. Redis 영속
- 이름 있는 볼륨 `redisdata`를 `/data`에 붙인다 (`volumes:` 최상위에 `redisdata:` 추가)
- 명령: `redis-server --appendonly yes --appendfsync everysec` (RDB 기본 스냅샷 규칙은 그대로 둔다. Redis 7은 AOF가 켜져 있으면 AOF로 복원하고, AOF 재작성 시 RDB 프리앰블을 쓴다)
- 결과: 컨테이너 재생성·`down`/`up`·호스트 재부팅 뒤에도 `rc:model:current`와 그 run의 hash, worker가 fold-in한 유저 벡터가 남는다. 잃는 범위는 최대 약 1초의 쓰기
- `docker compose down -v`는 지금처럼 모든 데이터를 지운다 (의도된 초기화)
- 타일 캐시(`place:tile:v1:*`, TTL 600초)도 같은 Redis라 함께 영속된다. TTL은 재시작 뒤에도 절대 만료 시각 기준으로 유지되므로 동작은 같다
- `maxmemory`·축출 정책은 넣지 않는다 (아래 결정 2)

### 2. 호스트 바인딩
- postgres: `"127.0.0.1:5432:5432"`, redis: `"127.0.0.1:6379:6379"`. 다른 서비스의 기존 표기(`"127.0.0.1:9094:9094"`)와 같은 형식
- 컨테이너끼리는 서비스 이름(`postgres:5432`, `redis:6379`)으로 붙으므로 영향 없음
- `.env.example`의 `RC_DB_URL=...localhost:5432`, `REDIS_URL=redis://localhost:6379/0` 그대로 동작

### 3. 로그 로테이션
- compose 상단에 확장 필드 하나를 두고 모든 서비스에 붙인다:
  ```yaml
  x-logging: &default-logging
    driver: json-file
    options:
      max-size: "10m"
      max-file: "3"
  ```
  각 서비스에 `logging: *default-logging`. 컨테이너당 최대 약 30MB
- 드라이버는 `json-file` 유지: `docker compose logs`, Alloy의 Docker API 수집(7일차)이 지금과 같게 동작한다
- 대상: 오래 도는 서비스 전부(postgres, redis, auth, recommend, recommend-worker, place, gateway, web, kafka, loki, alloy, prometheus, grafana). 일회성 `k6`에도 붙여도 무방하지만 필수는 아니다

### 4. 정적 검사 스크립트
- `infra/compose_check.sh` (신규, sh + `jq`): `docker compose --env-file .env.example --profile app --profile obs config --format json`의 결과를 읽어 아래를 검사하고, 하나라도 어기면 메시지와 함께 종료 코드 1
  - (a) `gateway`를 뺀 모든 서비스의 공개 포트 `host_ip`가 `127.0.0.1`
  - (b) `redis`의 `/data`가 이름 있는 볼륨 `redisdata`이고 명령에 `--appendonly yes`가 있다
  - (c) 오래 도는 서비스 전부(위 3의 대상)의 `logging.driver`가 `json-file`이고 `max-size`·`max-file`이 있다
- 컨테이너를 띄우지 않으므로 Docker 데몬 없이도(compose CLI만 있으면) 돈다. `infra-deploy-vm.md`의 운영 override 검사도 이 스크립트를 확장한다
- CI 편입은 결정 4 참고

### 4-1. 재시작 정책 (2026-12-11 사용자 결정, 결정 3을 뒤집음)
- 오래 도는 서비스 전부(`postgres`, `redis`, `auth`, `recommend`, `recommend-worker`, `place`, `gateway`, `web`, `loki`, `alloy`, `prometheus`, `grafana`)에 `restart: unless-stopped`. 일회성 `k6`에는 넣지 않는다
- 이유: OrbStack(Docker)을 껐다 켜면 관측 스택과 worker만 되살아나고 나머지는 내려가 있어, 앱에서 추천이 안 나오는 원인을 찾기 어려웠다
- Docker가 다시 뜰 때는 `depends_on` 순서가 지켜지지 않는다. DB·Redis보다 먼저 뜬 서비스가 실패하더라도 재시작으로 결국 정상이 되어야 한다
- 검사 스크립트 4에 (d)를 더한다: 위 서비스의 `restart`가 `unless-stopped`가 아니면 종료 코드 1, 메시지에 서비스 이름과 `restart`

### 5. README
- "로컬 실행" 절의 포트 설명에 postgres·redis도 `127.0.0.1`만이라는 것을 추가하고, "모델 초기화가 필요하면 `docker compose down -v` 또는 재학습" 한 줄을 넣는다

## API
없음. `contracts/` 변경 없음.

## 인수 조건

### 정적 검사 (Docker 데몬 불필요, `infra/compose_check.sh`)
- [ ] Given 변경 후 `docker-compose.yml` When `sh infra/compose_check.sh`를 실행하면 Then 종료 코드 0이다
- [ ] Given postgres 포트를 `"5432:5432"`로 되돌린 임시 사본 When 검사하면 Then 종료 코드 1이고 메시지에 `postgres`와 `127.0.0.1`이 있다 (검사가 실제로 잡는지 확인. 사본은 `COMPOSE_FILE`이나 `-f`로 지정)
- [ ] Given redis 볼륨 줄을 지운 임시 사본 When 검사하면 Then 종료 코드 1이고 메시지에 `redis`가 있다
- [ ] Given 한 서비스(예: `place`)의 `logging`을 지운 임시 사본 When 검사하면 Then 종료 코드 1이고 메시지에 그 서비스 이름이 있다

- [ ] Given 한 서비스(예: `place`)의 `restart`를 지우거나 `no`로 바꾼 임시 사본 When 검사하면 Then 종료 코드 1이고 메시지에 그 서비스 이름과 `restart`가 있다

### 재시작 정책 (2026-12-11 추가, Docker 필요)
- [ ] Given 새 compose로 띄운 스택 When 오래 도는 서비스들의 `HostConfig.RestartPolicy.Name`을 보면 Then 모두 `unless-stopped`다
- [ ] Given 기동된 스택 When `place` 컨테이너 안의 주 프로세스가 비정상 종료하면(예: `docker compose exec place sh -c 'kill -9 1'`이 안 먹으면 호스트에서 컨테이너 주 프로세스를 죽인다. `docker kill`은 수동 정지로 취급되어 쓰지 않는다) Then 사람 개입 없이 다시 떠서 추천 API가 200이다. 확인할 수 없는 환경이면 그 사실을 리포트에 적는다
- [ ] Given `postgres`·`redis`가 멈춘 상태 When `auth`·`place`·`recommend`·`gateway`를 먼저 시작하고 30초 뒤 `postgres`·`redis`를 시작하면 Then 3분 안에 gateway 경유 추천 API가 200이다

### 실기동 (Docker 필요, README 절차 1~4로 학습까지 마친 상태)
- [ ] Given 학습을 마쳐 `rc:model:current = R`인 상태 When `docker compose --env-file .env.dev --profile app down`(볼륨 유지) 후 `up -d --wait`하면 Then `redis-cli GET rc:model:current`가 `R`이고, `HLEN rc:model:R:users`·`HLEN rc:model:R:items`가 down 전과 같고, `curl "localhost:8080/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=10" -H 'X-User-Id: 1000000'`의 `strategy`가 `als`다
- [ ] Given 같은 상태 When `docker compose --env-file .env.dev up -d --force-recreate redis` 후 healthy가 되면 Then `rc:model:current`가 그대로다
- [ ] Given 리뷰 1건으로 신규 유저 U가 fold-in된 직후(`HEXISTS rc:model:R:users U` = 1, `infra/e2e/review_changes_recommend.sh` 흐름) When 2초 기다린 뒤 redis 컨테이너를 `docker compose restart redis`하면 Then `HEXISTS`가 여전히 1이다 (AOF everysec)
- [ ] Given 기동된 redis When `redis-cli CONFIG GET appendonly`를 실행하면 Then `yes`다
- [ ] Given 기동된 스택 When `docker compose port postgres 5432`와 `docker compose port redis 6379`를 실행하면 Then 각각 `127.0.0.1:5432`, `127.0.0.1:6379`다
- [ ] Given 기동된 스택 When 호스트의 LAN IP로 붙어 보면(`nc -z -w 2 <LAN IP> 5432`, `nc -z -w 2 <LAN IP> 6379`. macOS는 `lsof -nP -iTCP:5432 -sTCP:LISTEN`, Linux는 `ss -ltn 'sport = :5432'`로 리슨 주소 확인) Then 연결이 거부되고 리슨 주소가 `127.0.0.1`이다
- [ ] Given 기동된 스택 When `docker inspect --format '{{json .HostConfig.LogConfig}}' <place 컨테이너>`를 실행하면 Then `{"Type":"json-file","Config":{"max-file":"3","max-size":"10m"}}`다
- [ ] Given 변경 후 When 기존 종단 스크립트 `sh gateway/smoke.sh`와 `sh infra/observability/smoke.sh`를 실행하면 Then 둘 다 종료 코드 0이다 (바인딩·로깅 변경이 Loki 수집과 gateway 경로를 깨지 않음)

## 비범위
- gateway 9000의 바인딩 변경: 개발 PC의 클라이언트 진입점이고, R3에서 같은 LAN의 휴대폰이 로컬 서버로 붙을 수 있어 지금처럼 둔다. 운영에서는 Caddy 뒤로 숨긴다 (운영 override)
- Redis 비밀번호(`requirepass`)·Postgres 서비스별 롤: 포트를 `127.0.0.1`로 닫는 것으로 이번 위험을 막는다. 운영 비밀값은 배포 스펙에서 다룬다
- Redis 백업: 모델은 재학습으로 복구된다 (로드맵 R2 "Redis 벡터는 재학습으로 복구"와 같음)
- 리소스 제한(`mem_limit`, `cpus`): 측정 근거(운영 서버의 `docker stats`)가 생긴 뒤 배포 스펙에서 판단
- Kafka 데이터·Loki 등 다른 저장소: 이미 이름 있는 볼륨이 있다

## 결정 사항
| # | 결정 | 이유 | 버린 대안 |
|---|---|---|---|
| 1 | Redis는 **AOF(everysec) + 기본 RDB**, 이름 있는 볼륨 | worker fold-in이 계속 쓰므로 스냅샷 사이 손실(최대 수 분~1시간)보다 1초 손실이 낫다. 데이터가 작아(유저·음식점 각 약 1만 벡터) AOF 비용이 무시할 만하다 | RDB만(볼륨만 추가): 학습 직후 스냅샷 전에 재시작하면 새 run을 잃을 수 있다. 다만 interaction은 DB에 있어 재학습으로 복구되므로, 비용 차이가 있었다면 충분한 대안이었다. 영속 없음 + 기동 시 자동 학습: 기동 시간이 길어지고 학습 실패가 기동 실패가 된다 |
| 2 | `maxmemory`·축출 정책을 넣지 않는다 | `allkeys-lru` 등은 모델 hash를 지울 수 있어 추천이 조용히 깨진다. 지금 데이터는 수십 MB 수준이다 | `maxmemory` + `volatile-ttl`(TTL 있는 타일 캐시만 축출): 근거 있는 상한값이 없어 미룬다. 운영 측정 뒤 재검토 |
| 3 | ~~개발 compose에 앱 재시작 정책을 넣지 않는다~~ → **뒤집음 (2026-12-11 사용자): 4-1대로 넣는다** | 기존 결정(기동 실패가 재시작 루프로 가려지면 안 됨) 유지. 운영 override가 덮어쓴다 | 기본 compose에 `unless-stopped`: 개발 중 크래시가 눈에 안 띈다 |
| 4 | `infra/compose_check.sh`를 CI에 넣는 것은 **추천하되 승인 필요** (`ci-python.yml`에 job 하나, 러너에 compose·jq 기본 설치됨) | 포트를 실수로 다시 여는 변경을 PR에서 잡는다 | CI 없이 수동 실행만: 운영 override까지 생기면 사람이 잊기 쉽다 |
| 5 | 로그는 compose 확장 필드(`x-logging`)로 서비스별 지정 | 저장소에 남아 리뷰되고, 개발 PC와 서버에 똑같이 적용된다 | Docker 데몬 `daemon.json` 기본값: 서버마다 수작업이고 개발 PC(OrbStack)에는 적용 방식이 다르다. `local` 드라이버: 압축·기본 로테이션이 있지만 기존 `json-file` 동작을 바꿀 이유가 약하다 |

## 문서 이탈 (근거 위치)
- [infra-compose-fullstack.md](infra-compose-fullstack.md) "데이터 적재" 절: "compose가 postgres를 `5432`로 노출하고 있어 기본 접속값(`localhost:5432`)이 그대로 맞는다" → `127.0.0.1` 바인딩 뒤에도 같은 PC에서는 그대로 맞으므로 동작 차이는 없다. 승인된 스펙이라 고치지 않고 이 문서가 이어 받는다
- `docker-compose.yml` 주석 "Grafana ... 127.0.0.1 바인딩 전제의 로컬 전용 설정"과 같은 원칙을 postgres·redis로 넓히는 것이라 충돌은 없다

## 태스크 (반나절)
1. T1 `infra/compose_check.sh` 작성 → 지금 compose에서 실패하는 것 확인 (TDD의 실패 단계)
2. T2 compose 변경(Redis 볼륨·AOF, 두 포트, `x-logging`) → 검사 통과
3. T3 실기동 인수 조건 확인, 기존 smoke 두 개 재실행
4. T4 README 갱신, (결정 4 승인 시) CI job 추가

## 승인 필요 질문
1. Redis 영속을 AOF everysec로 할지 (추천) / RDB만으로 할지
2. `maxmemory` 미설정 유지 (추천)
3. `infra/compose_check.sh`를 CI에 넣을지 (추천: 넣음)
4. 로그 로테이션 값 `10m × 3` (추천) 그대로 갈지

## 근거가 약한 부분
- "익명 볼륨이라 `down`/`up`에서 사라지고 `--force-recreate`는 compose가 익명 볼륨을 넘겨 줘 남는다"는 Docker Compose 동작에 대한 기억이다. T3 전에 현재 compose에서 재현해 "현재 상태" 표를 확인한다 (재현 결과가 다르면 문제 설명만 고치고 해결책은 같다)
- Redis 7 기본 RDB 규칙(설정 파일 없을 때 `save 3600 1 300 100 60 10000`)도 기억에 의존한다. 결정 1에는 영향 없음
- LAN 접근 차단 확인은 개발 PC(OrbStack) 환경에 따라 `nc` 결과 해석이 다를 수 있다. 리슨 주소 확인(`lsof`/`ss`)을 주 판정으로 쓴다
