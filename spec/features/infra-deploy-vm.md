# 운영 배포 (VM 1대 + Docker Compose)

- 서비스: infra (compose, CI/CD, 서버 스크립트), gateway·web 설정 일부 / 관련 단계: 출시 트랙 R2 ([app-store-release-roadmap.md](../plan/app-store-release-roadmap.md)) (2~3일)
- 상태: **승인됨 (2026-12-24, 추천안대로)**. T1 구현 완료, T2부터 남음. 도메인은 2026-12-27에 DuckDNS로 정했다(D2)
- 배포 트리거: `main` 병합 시 운영 배포. `develop`은 CI(테스트·빌드)만 돈다. release 브랜치는 만들지 않고 `develop` → `main` PR로 출시한다
- 작성: 2026-12-08 (기획자), 수정: 2026-12-15 (팀장), 2026-12-24 (승인, T1)
- 전제: k8s 없이 **VM 1대 + Docker Compose**, **AWS Lightsail 서울 2GB(월 US$12, 기존 계정)**, Terraform 필수

### 2026-12-15 변경 (2026-12-08 초안에서 바뀐 것)
| # | 초안 | 지금 | 이유 |
|---|---|---|---|
| 1 | Actions가 SSH로 `deploy.sh` 실행 (push) | 서버 타이머가 git을 보고 따라간다 (pull) | CI에 서버 키를 맡기지 않는다 |
| 2 | 서버에서 obs 전체 | 서버는 Alloy만, 맥에서 Loki·Grafana·Prometheus | 2GB 메모리, 서버 포트를 새로 열지 않는다 |
| 3 | 합성 유저로 ALS 학습, `strategy=als` 확인 | 합성 유저·학습 없음, 취향 추천(`engine=taste`) | 2026-12-11 가짜 데이터 삭제 |
| 4 | kafka 컨테이너 | 없음 (Redis Streams) | 2026-12-09 전환 |
| 5 | 첫 3개월 무료 | 처음부터 월 US$12, Budgets 월 US$15 알림 | 2026-12-15 콘솔 가격. 기존 계정은 새 프리티어 대상이 아니다 |
| 6 | 백업 = 객체 스토리지 | Lightsail 자동 스냅샷 + 서버 `pg_dump` 7개 + 맥 `rsync` | S3·버킷을 쓰지 않는다 |
| 7 | Terraform 자격 증명 없음 | IAM 사용자 `tastile-terraform`(`lightsail:*`만), state는 맥 로컬 | 최소 권한 |

- 선행: [infra-runtime-hardening.md](infra-runtime-hardening.md) (Redis 영속·127.0.0.1 바인딩·로그 로테이션이 기본 compose에 들어가 있어야 한다)

## 2단계 구성
| 단계 | 기간 | 어디서 | 공개 범위 | 비용 |
|---|---|---|---|---|
| S1 개발·앱 개발 | 지금 ~ 심사 제출 전 | 개발 맥의 compose 그대로 | **Tailscale Serve**(내 tailnet 기기만, 폰 실기기 테스트). 짧은 외부 시연만 Funnel(`https://<기기>.<tailnet>.ts.net`, 포트 443) | 0원 |
| S2 운영 | 이 스펙 승인 뒤부터 상시 | Lightsail 서울 2GB 1대, **Terraform으로 생성** | 공개 도메인 + HTTPS | US$12/월 (2026-12-15 콘솔 확인, VAT 별도 여부 미확인) |

- S1은 운영 서버가 아니다: 맥 잠자기·재부팅·가정 회선에 묶이고 Funnel은 사용자 도메인을 못 붙인다. 앱 심사·출시용 주소로 쓰지 않는다
- S1 작업: `infra/tailscale/README.md`(Serve·Funnel 명령, 네이버 지도 Web 서비스 URL에 `ts.net` 주소 추가), 앱 개발용 API 주소 설정 방법. 코드 변경 없음
- S2 작업: 이 문서의 나머지 전부 + 아래 Terraform

### Terraform (S2, 필수)
- `infra/terraform/` (신규): 서버(인스턴스), 방화벽(22는 운영자 IP만, 80/443 공개), 고정 공인 IP, (선택) DNS 레코드. 상태 파일은 맥 로컬에만 둔다. `*.tfstate*`와 `*.tfvars`는 커밋하지 않는다(gitignore)
- 자격 증명: IAM 사용자 `tastile-terraform`의 Access Key. 권한은 `lightsail:*`만 주고 콘솔 로그인은 끈다. 키는 맥 `~/.aws/`의 프로필 `tastile`에만 둔다. 루트 계정은 MFA를 켜고 쓰지 않는다
- 서버 접속: 맥에서 만든 SSH 키(`~/.ssh/tastile`)의 공개키만 `aws_lightsail_key_pair`로 등록한다. 22번은 운영자 IP에만 연다
- 자동 스냅샷을 켠다 (`aws_lightsail_instance`의 자동 스냅샷 add-on)
- 클라우드: **AWS Lightsail 서울 2GB 번들**(x86, US$12). Terraform `aws_lightsail_instance`·`aws_lightsail_static_ip`·`aws_lightsail_instance_public_ports`. x86이라 멀티 아키텍처 빌드는 하지 않는다 (amd64만)
- 2GB가 측정상 모자라면(아래 메모리 예산 초과·OOM) 4GB 번들(US$24)로 Terraform 변수 하나만 바꿔 올린다
- 스왑 파일 2GB를 부트스트랩에서 만든다 (2GB 번들의 OOM 완충, 상시 스왑 사용량은 확인 기록에 남긴다)
- 비용 규칙: ALB·NAT 게이트웨이·RDS·ElastiCache·MSK·Route 53 호스팅 영역·ECR·CloudWatch 로그를 쓰지 않는다 (DNS는 레지스트라 기본, 이미지는 GHCR, 백업은 스냅샷과 서버 디스크). AWS Budgets 알림을 월 US$15에 건다 (IAM 사용자 권한 밖이라 사람이 콘솔에서 한 번 만든다). 스냅샷 요금은 GB당 따로 붙는다

### 메모리 예산 (S2, 2GB 서버 + 스왑 2GB. 앱 합계 1.5GiB 이하 목표)
| 컨테이너 | 운영 설정 (`docker-compose.prod.yml`) | 목표 |
|---|---|---|
| place (JVM) | `-Xmx256m`, `-XX:MaxMetaspaceSize=128m`, `-XX:+UseSerialGC`, Hikari 풀 5 | ≤ 400MiB |
| gateway (Kong) | 워커 1 (지금 2개일 때 183MiB) | ≤ 130MiB |
| postgres | `shared_buffers=64MB`, `max_connections=40` | ≤ 200MiB |
| redis | `maxmemory 128mb`, `volatile-lru` (스트림·모델 키에 TTL을 두지 않으므로 지워지지 않는다) | ≤ 150MiB |
| auth, recommend, recommend-worker, web, caddy | 기본 (uvicorn 워커 1) | 합계 ≤ 350MiB |
| alloy | 로그만 읽어 맥의 Loki로 보낸다 | ≤ 60MiB |
| Loki·Grafana·Prometheus·k6 | **운영 서버에 띄우지 않는다** (맥에서 띄운다) | 0 |

- 실측 근거 (2026-12-15, `develop` 00903a7, `--profile app`, 데이터 없음, Windows Docker Desktop): 합계 **872MiB** (place 412, gateway 183, postgres 90, auth 70, recommend 55, worker 47, web 10, redis 4). 34만 곳 적재와 JVM 힙 증가를 더하면 1.3~1.6GB로 예상한다. 그래서 2GB + 스왑 2GB + 컨테이너별 `mem_limit`로 정했다. 1GB는 안 된다
- `mem_limit`(목표가 아니라 넘으면 안 되는 상한, 2026-12-24 T1에서 정함): place 448m, postgres 256m, gateway·redis 160m, auth 224m, recommend 128m, recommend-worker 96m, caddy 64m, web 32m. 합계 1568MiB이고 T6의 alloy-agent 64m을 더하면 1632MiB다. (2026-12-27 수정: 운영 서버에서 auth가 시작할 때 최대 170MiB, 평소 117MiB를 써서 128m에서는 강제 종료됐다. auth만 224m으로 올리고 상한 합계도 그만큼 올렸다. 실제 사용량 기준은 아래 인수 조건의 1.5GiB 그대로다) 앱 4개의 값은 실데이터로 재지 않았으므로 T4의 부하 측정에서 조정한다
- 인수 조건: 부트스트랩 직후와 k6 가벼운 부하(VU 10, 1분) 중 `docker stats` 합계 ≤ 1.5GiB, OOM 재시작 0회. 2GB에서 실패하면 4GB로 올리고 그 측정값을 남긴다. 결과를 "확인 기록"에 남긴다. 기본 개발 compose 값은 바꾸지 않는다 (운영 override에서만)

### 버린 대안: PaaS (2026-12-08 사용자 질문)
- App Runner·Render·Railway·Fly.io 같은 PaaS는 **서비스 1개 단위 과금**이라 우리 구성(auth·place·recommend·worker·gateway·web 6개 + Postgres(PostGIS)·Redis)을 올리면 서비스마다 요금이 붙고, 관리형 DB·Redis가 각각 VM 한 대 값보다 비싸다. 백엔드 1개짜리 앱에는 맞지만 MSA 구성에는 VM 1대가 가장 싸다
- 모노리스로 합치면 PaaS 무료·저가 구간에 들어갈 수 있지만, 이 프로젝트의 목적(폴리글랏 MSA·이벤트 구조)과 반대라 하지 않는다

- 인수 조건 추가 (Terraform): `terraform fmt -check`, `terraform validate` CI 통과 / `terraform plan`에 고정 IP·방화벽 규칙(22 제한, 80/443 공개)이 있다 / `git ls-files infra/terraform`에 `.tfstate`·`.tfvars` 없음

## 외부에 보이는 변경 목록
| 대상 | 변경 |
|---|---|
| 새 공개 진입점 | `https://api.<도메인>` (443). 경로는 지금 gateway와 같다: `/api/v1/auth/*`, `/api/v1/places/*`, `/map/` |
| `http://api.<도메인>` (80) | `https://`로 308 리다이렉트 (Caddy 기본) |
| API 응답 필드·상태코드·에러코드 | **없음** (`contracts/` 변경 없음). 운영에서도 개발과 같은 이미지·같은 Kong 설정 |
| 운영 서버 호스트 포트 | 80·443만 공개(+ SSH 22). gateway 9000을 포함한 나머지는 공개하지 않는다 |
| 네이버 지도 | NCP 콘솔 Maps 앱의 Web 서비스 URL에 `https://api.<도메인>` 추가 (기존 `http://localhost:9000` 유지) |

## 목적
빈 서버 한 대에서 스크립트 한 번으로 "HTTPS로 추천이 나오는 상태"까지 가고, 이후에는 main 병합만으로 배포되며, DB를 잃어도 백업으로 되돌릴 수 있게 한다. 로드맵 R2 완료 기준(`https://api.<도메인>`에서 추천 호출 성공, main 병합 → 자동 배포, 백업 복구 리허설 1회)을 이 문서의 인수 조건으로 옮긴다.

## 범위 밖 (명시)
- **앱 전용 API는 이 스펙 범위 밖이다 (로드맵 R1)**: 탈퇴, 로그아웃·세션 폐기, 리프레시 재사용 감지, 호출 제한(Kong `rate-limiting`), `GET /api/v1/meta/app`. R1이 끝나면 호출 제한 설정을 운영 override에 얹는 것은 R1 스펙이 다룬다
- 개인정보처리방침 `/privacy`, 심사용 데모 계정 (R4)
- k8s·다중 서버·무중단 배포(블루그린), Postgres 서비스별 롤 분리, 관리형 DB
- ALS 학습과 합성 유저 적재: 기본 추천은 `PLACE_RECOMMEND_ENGINE=taste`다. 실제 회원 100명이 각각 5곳 이상 기록을 남기면 다시 본다 ([place-taste-recommend](place-taste-recommend.md))

## 전체 그림

```mermaid
flowchart LR
  Dev[개발자 PR → main 병합] --> GA[GitHub Actions<br/>테스트 → 이미지 빌드]
  GA -->|push| GHCR[(GHCR<br/>tastile-auth/place/recommend:sha)]
  GA -->|이미지 태그 커밋| DB[(git: deploy 브랜치)]
  subgraph VM[VM 1대 · Docker Compose]
    T[systemd timer] -->|바뀌었으면 pull, up| Caddy
    Caddy[caddy :80/:443] --> GW[gateway:8000]
    GW --> WEB[web] & AUTH[auth] & PLACE[place]
    PLACE -.engine=als일 때만.-> REC[recommend]
    PLACE --> RD[(redis 127.0.0.1, AOF, Streams)]
    RD --> WK[recommend-worker]
    PG[(postgres 127.0.0.1)]
    AL[alloy]
  end
  T -->|git fetch| DB
  T -->|docker pull| GHCR
  subgraph Mac[운영자 맥]
    LK[loki] --> GF[grafana :3000]
    PR[prometheus] --> GF
    K6[k6] --> PR
  end
  AL -->|ssh -R 3100 터널| LK
  VM -->|매일 pg_dump 7개, 가끔 rsync| Mac
  U[외부 업타임 체크] -->|HTTPS| Caddy
```

## 동작

### 1. 서버 준비 (사람이 한 번, README "운영" 절에 절차로)
- OS: Ubuntu 24.04 LTS x86_64. 설치: Docker Engine + compose 플러그인(v2.24 이상, `!reset` 태그 필요), git, uv, jq
- SSH: 키 인증만(비밀번호 로그인 끔). 배포용 사용자 `deploy`(docker 그룹, `sudo loginctl enable-linger deploy`: 배포 타이머는 `deploy`의 systemd user 타이머라 로그아웃 뒤에도 돌아야 한다). 클라우드 방화벽은 SSH·80·443만 허용. SSH 포트는 22가 아닌 번호를 쓰고, 값은 `terraform.tfvars`(git 밖)에만 둔다 (2026-12-27 사용자 요청: 22를 닫고, 포트 번호를 저장소에 남기지 않는다)
- Docker는 `ufw` 규칙을 우회해 공개 포트를 연다. 그래서 공개 여부는 **compose 포트 바인딩**(127.0.0.1)과 **클라우드 방화벽** 두 겹으로 막고, `ufw`에 의존하지 않는다
- 저장소: `/srv/tastile`에 git clone (compose 파일, `gateway/`, `web/`, `infra/` 설정을 bind mount로 쓰므로 체크아웃이 필요하다). 배포 때는 특정 커밋으로 `checkout --detach`
- DNS: `api.<도메인>` A 레코드 → 서버 고정 공인 IP

### 2. 운영 compose override (`docker-compose.prod.yml`, 신규)
기본 `docker-compose.yml` 위에 얹는다. 서버에서는 항상 래퍼 `infra/deploy/compose.sh`(신규)로 부른다: `docker compose -f docker-compose.yml -f docker-compose.prod.yml --env-file .env.prod --profile app "$@"`. (환경변수 `COMPOSE_FILE`·`COMPOSE_PROFILES`가 `--env-file`에서 읽히는지에 기대지 않기 위해)

| 대상 | 운영 값 |
|---|---|
| auth, place, recommend, recommend-worker | `image: ghcr.io/llama-w/tastile-<auth\|place\|recommend>:${IMAGE_TAG:?}` (worker는 recommend 이미지). 서버는 빌드하지 않는다 (`up --no-build`) |
| 오래 도는 서비스 전부 | `restart: unless-stopped`(기본 compose에 이미 있음)와 메모리 예산 표의 `mem_limit` |
| gateway | `ports: !reset []` (9000 비공개). compose는 override의 `ports`를 **덮어쓰지 않고 합치므로** `!reset`이 필요하다 |
| caddy (신규, 인프라 컨테이너. 서비스 4개 상한과 무관, web과 같은 취급) | `caddy:2.11.9-alpine`(2026-12-24 Docker Hub의 최신 2.x), 포트 `80:80`, `443:443`, `443:443/udp`, `infra/deploy/Caddyfile` 마운트, 볼륨 `caddydata:/data`(인증서), `caddyconfig:/config`. `depends_on: gateway(service_healthy)` |
| Caddyfile | `api.{$TASTILE_DOMAIN} { reverse_proxy gateway:8000 }` + `email {$ACME_EMAIL}`. 그 밖의 호스트 이름은 응답하지 않음 (`http:// { abort }`. 없으면 80번이 빈 200을 준다) |
| alloy | 기본 compose의 `alloy`는 `loki`에 의존하므로 쓰지 않는다. 서버 전용 `alloy-agent`(신규)를 두고 설정은 `infra/observability/alloy/config.prod.alloy`(신규, 라벨 `env="prod"`)를 쓴다. 포트는 공개하지 않는다. T1이 아니라 T6에서 넣는다 |
| postgres, redis, auth 8000, recommend 8001, place 8080 | 기본 compose의 `127.0.0.1` 바인딩 유지 (서버 안에서 `data/` 도구·디버깅용, 외부 비공개) |
| web | `NAVER_MAP_CLIENT_ID`는 `.env.prod`에서 |
| `obs`, `loadtest` profile | 운영에서 켜지 않는다 |

- `.env.prod`(서버에만, 권한 600, 커밋 금지): `POSTGRES_USER`, `POSTGRES_PASSWORD`(무작위 32자), `TASTILE_DOMAIN`, `ACME_EMAIL`, `NAVER_MAP_CLIENT_ID`, `KAKAO_REST_API_KEY`, `KAKAO_CLIENT_SECRET`, `KAKAO_REDIRECT_URI`. 이 8개뿐이다(`.env.example`의 `RC_DB_URL`·`REDIS_URL`·`NAVER_MAP_CLIENT_SECRET`은 컨테이너가 쓰지 않는다). 하나라도 비어 있으면 override의 `${이름:?}` 때문에 compose가 기동하지 않는다. 저장소에는 값이 빈 `.env.prod.example`만 둔다 (CLAUDE.md 9번 규칙과 같은 방식)
- 개발용 기본값 제거: `postgres/postgres`는 `.env.prod`에서 무작위 값으로 대체. 기본 compose의 `${...:-기본값}` 가운데 운영에서도 그대로 쓰는 것은 `PLACE_VIRTUAL_THREADS`(false)와 `PLACE_RECOMMEND_ENGINE`(taste)뿐이다. 카카오 3개와 `NAVER_MAP_CLIENT_ID`는 override가 필수 값으로 바꾼다
- JWT 키쌍: 서버에서 `seoul_restaurant_recsys_auth/.keys/`에 생성(부트스트랩). 기본 compose의 마운트 경로를 그대로 쓴다. 이미지·저장소에 들어가지 않는다
- `infra/compose_check.sh`(하드닝 스펙) 확장: `--prod` 옵션이면 두 파일 + `.env.prod.example`(검사용 더미 값 주입)로 `config`를 만들어 (a) `0.0.0.0` 공개 포트가 caddy의 80·443뿐 (b) 앱 서비스에 `build`가 아닌 `image`가 있고 태그가 `latest`가 아니다 (c) 오래 도는 서비스 전부 `restart: unless-stopped` (d) 운영 설정에 `loki`·`grafana`·`prometheus`·`k6`가 없고 서비스마다 `mem_limit`가 있는지를 검사한다

### 3. 부트스트랩 (`infra/deploy/bootstrap.sh`, 신규. 빈 서버 → 추천까지 한 번에)
서버의 `/srv/tastile`에서 `deploy` 사용자가 실행한다. **다시 실행해도 안전**(이미 된 단계는 건너뜀)해야 한다.

| 단계 | 동작 | 건너뛰는 조건 |
|---|---|---|
| 0 사전 점검 | docker·compose 버전(≥2.24), uv, jq, DNS(`api.<도메인>`이 이 서버 IP로 풀리는지) 확인. 실패 시 무엇이 없는지 출력하고 종료 1 | — |
| 1 비밀값 | `.env.prod`가 없으면 `.env.prod.example`을 복사하고 무작위 값(`openssl rand`)으로 `POSTGRES_PASSWORD`를 채운 뒤, 사람이 넣어야 할 빈 값(`TASTILE_DOMAIN`, `ACME_EMAIL`, `NAVER_MAP_CLIENT_ID`, 카카오 키)을 나열하고 종료 1. 권한 600 | `.env.prod`가 있고 필수 값이 다 차 있음 |
| 2 JWT 키 | `(cd seoul_restaurant_recsys_auth && uv run python -m scripts.generate_dev_keys)` (기존 스크립트 재사용. 이름은 dev지만 RSA 2048 PEM을 만드는 같은 일) | `.keys/private.pem`·`public.pem` 존재 |
| 3 기동 | GHCR 로그인(읽기 전용 토큰, 결정 D3) → `compose.sh pull` → `compose.sh up -d --no-build --wait` | — (멱등) |
| 4 음식점 적재 | `data/raw/`에 SEMAS CSV가 있으면 `semas`, 없으면 오류(운영은 실데이터만, 결정 D6). CSV(서울·경기·인천)는 사람이 `scp`로 올린다 | `place.restaurant` 행 수 > 0 |
| 5 타이머 등록 | `tastile-deploy.timer`(배포), `tastile-backup.timer`(백업)를 켠다 | 이미 켜져 있음 |
| 6 확인 | `https://api.<도메인>/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=10` 200, `/map/` 200 | — |

- `data/` 도구는 지금처럼 **서버 호스트에서 `uv run`** 으로 `127.0.0.1:5432`에 붙는다(하드닝 스펙의 바인딩 덕에 외부 비공개). DB 접속값은 `.env.prod`의 `POSTGRES_*`를 export해서 넘긴다

### 4. 배포 (pull 방식)
CI는 이미지를 만들고 "원하는 버전"을 git에 적는 데서 끝난다. 서버가 git을 보고 스스로 따라간다. CI는 서버에 접속하지 않는다.

**GitHub Actions** (`.github/workflows/deploy.yml`, 신규)
- 트리거: `main` push (D5) + `workflow_dispatch`(입력: 커밋 SHA, 롤백용)
- `concurrency: deploy-prod` (동시 실행 금지, 진행 중 취소하지 않음)
- 권한: `GITHUB_TOKEN`만 쓴다 (`packages: write`, 태그 커밋 잡만 `contents: write`). AWS 키와 서버 키는 GitHub에 없다
- 잡 순서:
  1. **test**: `ci-place.yml`·`ci-python.yml`을 `workflow_call`로 재사용한다 (두 파일에 `on: workflow_call` 추가)
  2. **build**: auth·place·recommend 이미지 3개를 `linux/amd64`로 빌드해 `ghcr.io/llama-w/tastile-<svc>:<커밋 SHA>`로 올린다. 캐시는 `type=gha`. 롤백이면 건너뛴다
  3. **release**: `deploy` 브랜치의 `release.env`에 `IMAGE_TAG=<커밋 SHA>`를 적어 커밋한다

- 원하는 버전을 `main`이 아니라 **별도 `deploy` 브랜치**에 적는다(D10). 봇이 `main`에 직접 커밋하지 않고, 태그 커밋이 다시 배포를 부르지 않는다

**서버** (`infra/deploy/pull-deploy.sh` + `tastile-deploy.timer`, 신규, 2분 간격)
1. `git fetch`로 `origin/deploy`의 `release.env`를 읽는다. 지금 버전과 같으면 끝낸다
2. 그 SHA로 `git checkout --detach` 한다 (compose·gateway·web 설정도 같은 커밋이 된다)
3. `compose.sh pull` → `compose.sh up -d --no-build --wait` (타임아웃 5분)
4. 공개 URL을 확인한다. 5초 간격으로 5분까지 다시 시도한다 (V15 인덱스 빌드 대비, [place-search-bigram.md](place-search-bigram.md))
   - NOTE: `pull-deploy.sh` 자체를 고친 변경은 **다음 배포부터** 적용된다. 스크립트가 시작할 때 함수를 읽고 나서 새 커밋으로 checkout 하기 때문이다 (2026-12-27 두 번 겪음) (place는 healthcheck가 없어 `--wait`가 기동 완료를 기다리지 않는다. 2026-12-27 V14 마이그레이션으로 place 기동이 45초 걸려 25초 확인이 실패했다)
5. 성공하면 `.deploy/current`와 `.deploy/previous`를 갱신한다. 실패하면 종료 1과 알림을 남기고, 같은 SHA를 자동으로 반복하지 않는다(`.deploy/failed`)

- 동시에 두 번 돌지 않게 `flock`을 건다
- `compose.sh`가 쓰는 `IMAGE_TAG`는 `.deploy/`의 값이다. `.env.prod`에는 적지 않는다
- 서버 자격 증명: GHCR `read:packages` 토큰, 저장소 읽기 전용 deploy key. 둘 다 읽기만 된다
- 롤백: `workflow_dispatch`에 이전 SHA를 넣는다. 마이그레이션(Flyway·Alembic)은 앞으로만 가므로 **스키마를 바꾼 배포의 롤백은 백업 복구가 필요할 수 있다** (README에 경고)
- 이미지 태그는 커밋 SHA만 쓴다. `latest`는 쓰지 않는다
- ArgoCD는 쓰지 않는다: k8s 전용이고 2GB 서버에 올릴 메모리가 없다. "git이 원본이고 서버가 따라간다"는 원리만 가져온다

### 5. DB 백업과 복구 리허설
세 겹이다. S3와 Lightsail 버킷은 쓰지 않는다.

| 겹 | 방법 | 되돌릴 수 있는 것 |
|---|---|---|
| 1 | Lightsail 자동 스냅샷 (매일) | 서버 전체 |
| 2 | `infra/deploy/backup.sh`: 매일 04:00 KST, DB 3개(`auth`, `place`, `rc`)를 `pg_dump -Fc`로 `/srv/tastile-backup/<db>-YYYYMMDD.dump`에 저장. 날짜 기준 최근 7개만 둔다 | DB 하나 |
| 3 | 맥에서 `infra/deploy/fetch-backup.sh`(`rsync`)를 손으로 실행 | 서버와 AWS 계정을 함께 잃은 경우 |

- 새 덤프 3개가 모두 성공한 뒤에만 오래된 파일을 지운다. 실패하면 종료 1, 로그, 알림(아래 7)을 남긴다
- 덤프 폴더 권한은 700이다 (계정 정보가 들어 있다)
- Redis는 따로 백업하지 않는다. 취향·리뷰·즐겨찾기의 원본은 Postgres에 있다. 볼륨(AOF)은 스냅샷에 함께 들어간다
- `infra/deploy/restore.sh <날짜> [--target scratch|prod]`: 기본 `scratch`는 임시 PostGIS 컨테이너에 세 DB를 복구하고 표별 행 수를 운영과 비교한 뒤 지운다. `prod`는 앱을 멈추고 운영 DB를 덮어쓴다(확인 프롬프트)
- 2GB 서버라 `scratch`는 덤프를 맥으로 가져와 맥에서 돌려도 된다
- 리허설 1회(인수 조건): `scratch` 복구로 행 수 일치 확인

### 6. 운영에서 관측 (맥에서 수집)
- 서버에는 Alloy만 둔다. Docker 소켓으로 컨테이너 로그를 읽는다. 맥의 Alloy는 서버 소켓을 읽을 수 없어서 서버에 하나가 필요하다
- 맥에서 `docker compose --profile obs up -d`로 Loki·Grafana·Prometheus를 띄운다. 지금은 Loki가 호스트 포트를 열지 않으므로 `127.0.0.1:3100` 바인딩을 기본 compose에 추가한다
- 맥에서 `infra/deploy/tunnel.sh`(신규)로 `ssh -N -R <서버 쪽 주소>:3100:127.0.0.1:3100 deploy@<서버>`를 연다. 서버의 공개 포트는 늘어나지 않는다
- 서버의 Alloy 컨테이너가 터널에 닿아야 한다. 컨테이너의 `localhost`는 서버 호스트가 아니므로 `alloy-agent`를 `network_mode: host`로 띄우고 `http://127.0.0.1:3100`으로 보낸다
- 대시보드에서 `env` 라벨로 `local`과 `prod`를 나눈다. 대시보드에 `env` 선택이 없으면 추가한다
- k6는 맥에서 서버로 쏘고 결과는 맥 Prometheus로 보낸다 (지금 구조 그대로)

**한계**
- 터널이 끊긴 동안의 로그는 Alloy가 잠시 재시도한 뒤 버릴 수 있다. 오래 끊긴 구간은 서버의 Docker 로그(로테이션 범위)에서 직접 본다
- Docker 소켓은 읽기 전용으로 마운트해도 Docker API 전체 권한과 같다. Alloy 포트를 공개하지 않는 것으로 위험을 줄인다
- 서버가 죽었는지는 외부 업타임 체크가 알려 준다 (아래 7)

### 7. 알림
- 외부 업타임 체크(무료 서비스, 5분 주기) → `https://api.<도메인>/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=1` 200 기대. 로드맵의 `/api/v1/meta/app`은 R1에서 생기므로, 그 전까지는 인증 없이 gateway·place·DB를 모두 지나는 이 경로를 쓴다
- 이미지 빌드 실패: GitHub 기본 이메일 알림. 서버의 배포 실패: `pull-deploy.sh`가 백업 실패와 같은 수신처로 알린다
- 백업 실패: `backup.sh` 실패 시 같은 수신처로 통지 (수신처 결정 D7: 이메일이면 업타임 서비스와 같은 주소, 디스코드면 웹훅 `curl`)
- Grafana 알림 2개(5xx 비율, worker `review event skipped` 급증)는 하지 않는다. Grafana가 맥에 있어 꺼져 있을 때가 많다

### 8. 네이버 지도
- NCP 콘솔 > Maps > 앱 > Web 서비스 URL에 `https://api.<도메인>` 추가 (포트 없음). 개발용 `http://localhost:9000`은 유지
- 같은 Client ID를 개발·운영에 함께 쓴다 (결정 D8)

### 9. 카카오 로그인
- 카카오 개발자 사이트의 카카오 로그인 Redirect URI에 `https://api.<도메인>/api/v1/auth/kakao/callback`을 추가한다("로그아웃 리다이렉트 URI"가 아니다). 기존 값은 유지한다
- `.env.prod`의 `KAKAO_REDIRECT_URI`를 같은 값으로 둔다

## API
없음. `contracts/` 변경 없음. 공개 진입점 주소만 바뀐다 (맨 앞 목록).

## 인수 조건

### 정적 검사 (Docker 데몬 불필요, CI에서 실행)
- [x] Given `docker-compose.prod.yml`과 `.env.prod.example` When `sh infra/compose_check.sh --prod`를 실행하면 Then 종료 코드 0이다
- [x] Given gateway의 `ports: !reset []`를 지운 임시 사본 When `--prod` 검사하면 Then 종료 코드 1이고 메시지에 `gateway`와 `9000`이 있다
- [x] Given 한 앱 서비스의 이미지 태그를 `latest`로 바꾼 임시 사본 When 검사하면 Then 종료 코드 1이다
- [x] Given 운영 설정에 `grafana`를 켠 임시 사본 When 검사하면 Then 종료 코드 1이다
- [x] Given 한 서비스의 `mem_limit`를 지운 임시 사본 When 검사하면 Then 종료 코드 1이다
- [x] Given 저장소 When `git ls-files | grep -E '^\.env\.prod$|\.pem$'`을 실행하면 Then 출력이 없다

### 스크립트 단위 (Docker 없이, `bats` 또는 sh 테스트. 외부 명령은 PATH 앞에 둔 가짜 스크립트로 대체)
- [ ] Given `.env.prod`가 없는 디렉터리 When `bootstrap.sh`를 실행하면 Then `.env.prod`가 권한 600으로 생기고 `POSTGRES_PASSWORD`가 32자 이상 무작위 값이며, 빈 필수 값 이름(`TASTILE_DOMAIN` 등)을 출력하고 종료 코드 1이다
- [ ] Given 필수 값이 다 찬 `.env.prod`와 이미 있는 `.keys/*.pem` When `bootstrap.sh`의 키 단계를 실행하면 Then 키 생성 명령이 호출되지 않는다 (가짜 `uv`의 호출 기록이 비어 있음)
- [ ] Given `release.env`의 SHA가 지금 버전과 같음 When `pull-deploy.sh`를 실행하면 Then `docker`가 호출되지 않고 종료 코드 0이다
- [ ] Given 새 SHA와 실패하는 가짜 `docker compose up --wait` When `pull-deploy.sh`를 실행하면 Then 종료 코드 1이고 `.deploy/current`는 이전 SHA 그대로이며 `.deploy/failed`에 새 SHA가 남는다
- [ ] Given `.deploy/failed`와 같은 SHA When 다시 실행하면 Then 배포를 반복하지 않는다
- [ ] Given 날짜가 다른 dump 9일 치 When `backup.sh`의 정리 단계를 실행하면 Then 오래된 2일 치만 지운다
- [ ] Given 실패하는 가짜 `pg_dump` When `backup.sh`를 실행하면 Then 종료 코드 1이고 기존 dump를 하나도 지우지 않는다

### 서버 실기동 (운영 서버, 1회 확인 후 결과를 이 문서 "확인 기록"에 남긴다)
- [ ] Given 준비(1절)만 된 빈 서버와 채워진 `.env.prod`, 업로드된 SEMAS CSV When `bootstrap.sh`를 실행하면 Then 종료 코드 0이고 6단계 확인이 모두 통과한다
- [ ] Given 부트스트랩이 끝난 서버 When `bootstrap.sh`를 한 번 더 실행하면 Then 적재 단계를 건너뛰었다는 메시지가 나오고 종료 코드 0이며 음식점 행 수가 그대로다
- [ ] Given 운영 서버 When 외부 PC에서 `curl -sI http://api.<도메인>/map/`를 실행하면 Then `308`이고 `Location`이 `https://`로 시작한다
- [ ] Given 운영 서버 When 외부 PC에서 `curl -s "https://api.<도메인>/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=10"`를 실행하면 Then 200이고 비로그인 추천이 나오며, 인증서 검증 오류가 없다 (`curl`의 기본 검증, `openssl s_client`로 TLS 1.2 이상)
- [ ] Given 취향을 고른 실제 로그인 계정 When 같은 경로를 `Authorization: Bearer`로 호출하면 Then 200이고 취향 추천이 나온다 (`strategy` 값은 [place-taste-recommend](place-taste-recommend.md) 기준)
- [ ] Given 폰 앱이나 브라우저 When 카카오로 로그인하면 Then 운영 주소로 돌아와 로그인된다
- [ ] Given 운영 서버 When 외부 PC에서 `nc -z -w 3 <서버 IP>` 로 22, 9000, 5432, 6379, 8080, 3000, 3100, 12345를 각각 시도하면 Then 전부 실패하고, 80·443만 성공한다 (SSH 포트는 운영자 IP에서만 성공)
- [ ] Given 브라우저 When `https://api.<도메인>/map/`을 열면 Then 네이버 지도가 인증 오류 없이 그려지고 추천 핀이 보인다
- [ ] Given 맥의 obs와 `tunnel.sh` When 서버에 요청을 보내면 Then 맥 `http://localhost:3000/d/tastile`에서 `env=prod` 로그가 보인다
- [ ] Given 실데이터가 적재된 서버 When 메모리 예산의 부하(VU 10, 1분)를 주면 Then 합계 1.5GiB 이하, OOM 재시작 0회다

### 배포 자동화
- [ ] Given `README` 한 줄만 바꾼 PR을 main에 병합 When `deploy` 워크플로가 끝나면 Then test·build·release 잡이 모두 성공하고, 5분 안에 서버 `.deploy/current`가 병합 커밋 SHA가 되며, `docker compose ps`의 앱 이미지 태그가 그 SHA다
- [ ] Given 테스트가 실패하는 커밋이 main에 들어간 상황(일부러 깨진 브랜치로 `workflow_dispatch` 시험) When 워크플로가 돌면 Then build·release 잡이 실행되지 않는다
- [ ] Given 저장소 설정 When GitHub secrets를 보면 Then AWS 키와 서버 SSH 키가 없다
- [ ] Given 직전 배포 SHA When `workflow_dispatch`로 그 SHA를 배포하면 Then 서버 `.deploy/current`가 그 SHA로 돌아가고 공개 URL 확인이 통과한다

### 백업·복구
- [ ] Given 운영 서버 When `backup.sh`를 수동 실행하면 Then `/srv/tastile-backup`에 `auth-`, `place-`, `rc-` dump 3개가 오늘 날짜로 생긴다
- [ ] Given 그 dump When `restore.sh <오늘> --target scratch`를 실행하면 Then 임시 컨테이너의 세 DB의 표별 행 수가 운영과 같다고 출력하고 임시 컨테이너가 지워진다 (복구 리허설 1회)
- [ ] Given 타이머 등록 후 다음 날 When 백업 폴더를 보면 Then 새 날짜의 dump 3개가 있다

### 문서
- [ ] Given README "운영" 절 When 처음 읽는 사람이 따라 하면 Then 서버 준비 → `.env.prod` → CSV 업로드 → `bootstrap.sh` → DNS·NCP Maps URL 등록 → 업타임 체크 등록 순서가 빠짐없이 있다 (팀장 리뷰로 확인)

## 결정 사항 (사용자 승인 필요, 번호 = 질문 번호)

### D1. 클라우드와 월 상한 — **결정됨 (2026-12-15)**: AWS Lightsail 서울 2GB, 월 US$12, 기존 계정
- 새 계정으로 프리티어를 받지 않는다. 새 프리티어는 신규 고객만 대상이고([AWS Free Tier FAQs](https://aws.amazon.com/free/faqs/)), 같은 사람이 다시 만들면 거절이나 정지 위험이 있다
- 월 알림 US$15. 메모리 인수 조건에 실패하면 4GB(US$24)를 다시 승인받는다
- 버린 대안: NCP(총액이 높고 가격 확인 실패), Oracle 무료(가입·자리 부족), GCP(무료는 1GB·미국), Hetzner(한국에서 느림), 집 서버(노트북은 들고 다닌다), PaaS(서비스마다 과금), RDS·Lightsail DB(월 약 US$15 추가)

### D2. 도메인 — **결정됨 (2026-12-27): DuckDNS 무료 서브도메인 `tastile.duckdns.org`**, 서버 주소는 `api.tastile.duckdns.org` (`TASTILE_DOMAIN=tastile.duckdns.org`)
- 사용자 판단: 앱 사용자는 서버 주소를 보지 않으므로 돈을 들이지 않는다. 개인정보 처리방침·지원 URL은 GitHub Pages로 둔다
- 고정 IP라 DuckDNS 화면에서 IP를 한 번만 넣는다. DuckDNS 토큰은 서버에 두지 않는다. Let's Encrypt HTTP-01은 그대로 쓴다
- 위험: DuckDNS가 멈추면 앱도 멈추고, 주소를 바꾸려면 앱 업데이트 심사가 필요하다. 그때 도메인을 사서 Caddy에 이름을 더하고 앱 업데이트에서 바꾼다
- 확인할 것: `api.tastile.duckdns.org`(하위 이름)가 같은 IP로 풀리는지 `dig`로 본다. 안 풀리면 Caddy 호스트를 `{$TASTILE_DOMAIN}` 그대로로 바꾼다
- 처음 추천(새 `.com` 구입)과 버린 대안: `tastile.app`·`tastile.com`은 이미 등록됨(2026-12-27 RDAP), `.kr` 구입(연 약 2만 원), 싼 신규 도메인(갱신가가 오르는 경우가 많다)
- 이전 추천: 새 `.com` 1개 구입, API·지도 모두 `api.<도메인>` 하나
- 레지스트라는 사용자가 고른다(가격 차이 작음, 연 약 1.5~2만 원 — 로드맵 추정값, 미확인). DNS는 레지스트라 기본 DNS로 A 레코드 1개
- 버린 대안: 루트 도메인에 지도, `api.`에 API로 나누기 — 같은 출처라 CORS가 필요 없는 지금 구조([web-map-page.md](web-map-page.md))를 깨고 인증서·Maps URL 등록이 둘이 된다

### D3. 이미지 레지스트리 — 추천: **GHCR (비공개 패키지)**
- GitHub 문서상 Container registry 저장·전송은 현재 무료(유료 전환 시 최소 1개월 전 공지). 출처: [How use of GitHub Packages is measured](https://docs.github.com/en/billing/concepts/product-billing/github-packages) (2026-12-08 확인). 저장소는 공개지만(2026-12-24 확인) 패키지는 비공개로 두므로 서버는 `read:packages` 범위의 토큰으로 로그인한다. 저장소가 공개라 `deploy` 브랜치의 배포 SHA도 공개되고, 비밀값은 어느 브랜치에도 두지 않는다
- 이미지 크기(로컬 기준 place 712MB, recommend 701MB, auth 400MB, 압축 전)는 무료 정책에서 문제없다. 정책이 바뀌면 오래된 SHA 태그 정리 워크플로를 추가한다
- 버린 대안: 서버에서 직접 빌드(레지스트리 없음, 가장 단순하지만 2GB 서버에서 Gradle·uv 빌드가 서비스 메모리와 경쟁하고 배포가 느려진다), Amazon ECR/NCP Container Registry(클라우드에 묶이고 소액이지만 유료)

### D4. TLS — 추천: **Caddy 컨테이너 + Let's Encrypt 자동 발급(HTTP-01)**
- 설정이 Caddyfile 3줄이고 갱신이 자동이다. 로드맵 R2와 같다
- 버린 대안: nginx + certbot(갱신 크론·재적재를 직접 관리), Cloudflare 프록시(도메인 DNS를 Cloudflare로 옮겨야 하고, 원본 서버 인증서 구성을 따로 해야 한다), Kong에서 TLS 종료(인증서 갱신 자동화가 없다)

### D5. 배포 트리거 — **main push 시 자동 배포 + 수동 재배포(`workflow_dispatch`)**. 적용은 서버가 pull
- Git Flow에서 `main`은 "배포 가능한 안정 버전"이다([git.md](../convention/git.md)). 로드맵 완료 기준도 "main 병합 → 자동 배포"
- 버린 대안: CI가 SSH로 배포(서버 키를 GitHub에 맡겨야 한다), 태그(`v*`) push 시 배포 — 릴리스 의식이 하나 늘고, 지금 1인 운영에는 이득이 작다. 심사 기간(R4) 배포 동결은 워크플로를 잠시 끄는 것으로 한다

### D6. 운영 데이터 — **결정됨 (2026-12-11)**: 실제 음식점(수도권 CSV)만
- 합성 유저·이벤트·음식점을 넣지 않는다. 리뷰와 별점은 실제 이용자 것만 쓴다

### D7. 알림 수신처 — 추천: **이메일 하나** (업타임 서비스·GitHub·백업 실패 모두 같은 주소)
- 버린 대안: 디스코드 웹훅(휴대폰 알림이 빠르지만 웹훅 URL이라는 비밀값이 하나 늘고 서비스마다 연동 방식이 다르다). 사용자가 디스코드를 평소에 더 본다면 바꾸는 것이 낫다

### D8. 네이버 지도 Client ID — 추천: 개발·운영 같은 앱(같은 Client ID)에 운영 URL 추가
- 버린 대안: 운영 전용 앱 분리(사용량 분리·키 교체가 깔끔하지만 지금 규모에서는 관리 대상만 늘어난다)

### D9. 백업 — **결정됨 (2026-12-14)**: 스냅샷 + 서버 `pg_dump` 7개 + 맥 `rsync`
- 버린 대안: S3·Lightsail 버킷(사진을 받기 전에는 필요 없다), 스냅샷만(DB 하나만 되돌리는 연습이 안 된다)

### D10. "원하는 버전"을 적는 곳 — 추천: **같은 저장소의 `deploy` 브랜치**
- 파일은 `release.env` 하나다. 봇이 이 브랜치에만 쓴다
- 버린 대안: `main`의 `deploy/` 폴더(봇이 `main`에 직접 커밋하고 CI 반복을 막는 필터가 필요하다), 배포 전용 저장소(다른 저장소에 쓸 토큰이 하나 더 필요하다)

### D11. 서버 비밀값 — 추천: **서버의 `.env.prod`(권한 600) 하나**
- 2026-12-14 검토에는 SOPS + age로 암호화해 git에 두는 안이 있었다. 서버와 운영자가 하나씩이라 지금은 파일 하나가 단순하다. 서버를 새로 만들 때 옮길 사본은 맥에 둔다
- SOPS를 고르면 "비밀값까지 코드로 관리"가 되지만 age 키 관리와 복호화 단계가 늘어난다

## 문서 이탈 (근거 위치)
- 기획서 §3 원칙 "쿠버네티스 배포 기준이라 Eureka, Config Server는 쓰지 않음"과 §9 "1주일 이후로 미루는 것: 쿠버네티스 배포": 첫 운영 배포는 k8s가 아니라 VM 1대 + compose다(2026-12-08 사용자 결정). 기획서 문구 정리는 팀장 몫
- [app-store-release-roadmap.md](../plan/app-store-release-roadmap.md) R2 "의존: R1(호출 제한·메타가 운영 설정에 들어감)": 이 스펙은 R1 없이도 완료되게 썼다. 업타임 체크 경로를 `/api/v1/meta/app` 대신 `/api/v1/places/recommend`로 두고, 호출 제한은 R1이 운영 override에 얹는다. **R1 전에 공개하면 가입·로그인 호출 제한 없이 열린 상태가 된다** (아래 질문 3)
- 로드맵 R2 표 "CI/CD: main 병합(또는 태그)": main으로 정했다(D5). "Grafana 알림 2개"는 Grafana가 맥으로 옮겨 가서 뺐다
- [infra-compose-fullstack.md](infra-compose-fullstack.md) "`restart` 정책은 넣지 않는다": 지금은 기본 compose에 `restart: unless-stopped`가 들어가 있어 운영 override에서 따로 넣지 않는다
- `infra/postgres/init.sql` 주석 "운영에서는 서비스별 롤로 분리한다": 이번 범위에서 하지 않는다(단일 계정 + 무작위 비밀번호 + 127.0.0.1). 운영 공개 후 과제로 남긴다 — 주석과 어긋난다
- [web-map-page.md](web-map-page.md) "Web 서비스 URL 등록(`http://localhost:9000`)": 운영 URL을 추가한다(기존 값 유지)
- 승인된 CI 파일(`ci-place.yml`, `ci-python.yml`)에 `workflow_call` 트리거를 추가한다

## 태스크 (순서)
사전(사람): AWS 루트 MFA → IAM 사용자 `tastile-terraform`과 Access Key → `aws configure --profile tastile` → Budgets 알림 → SSH 키 생성 → 도메인 구입 → GHCR 읽기 토큰 발급.

| # | 태스크 | 완료 기준 |
|---|---|---|
| T1 | `docker-compose.prod.yml`, `.env.prod.example`, Caddyfile, `compose.sh`, `compose_check.sh --prod` | 정적 인수 조건 통과 |
| T2 | `deploy.yml`(test → build → release) | GHCR에 이미지 3개, `deploy` 브랜치에 SHA |
| T3 | `infra/terraform/` | `fmt`·`validate` 통과, `plan` 검토 (`apply`는 사용자 확인 뒤) |
| T4 | `bootstrap.sh`, `pull-deploy.sh`와 타이머 (단위 테스트 먼저) | 외부에서 HTTPS 추천 200, 포트 차단, 자동 배포·롤백 1회 |
| T5 | `backup.sh`, `restore.sh`, `fetch-backup.sh` | scratch 복구 행 수 일치 |
| T6 | `alloy-agent`, `tunnel.sh`, 대시보드 `env` | 맥 Grafana에서 `env=prod` 로그 |
| T7 | 업타임 체크, 네이버·카카오 주소 등록, README "운영" 절 | 알림 시험 1회, 지도·카카오 로그인 확인 |

### 밀리면 뒤로 (먼저 빼는 순서)
1. 맥 로그 수집 (T6): 서버에서 `docker compose logs`로 대신한다
2. `deploy.yml`의 test 재사용 잡: PR CI만 믿는다
3. 백업 타이머: 수동 `backup.sh`와 리허설만 한다

**빼지 않는 것**: HTTPS 공개 진입점, 부트스트랩 스크립트, main → 자동 배포, 백업 복구 리허설 1회 (로드맵 R2 완료 기준).

## 사용자 승인 질문
이미 정한 것(D1, D5, D6, D9, 관측 위치, Terraform 권한)은 다시 묻지 않는다. 2026-12-08에 추천안대로 동의한 것은 D3(GHCR 비공개), D4(Caddy), D8(네이버 Client ID 공용)이다.

**2026-12-24 사용자 승인: "추천안대로 승인".** 아래 2~6은 추천안으로 확정이고, 1은 `api.<도메인>` 하나를 쓴다는 것만 확정이다(이름과 구입처는 나중에).

1. (D2) 도메인 이름과 살 곳. `api.<도메인>` 하나로 API와 지도를 모두 연다
2. (D7) 알림 수신처: 이메일(추천) / 디스코드
3. (공개 시점) 호출 제한(R1)을 넣기 전에 주소를 공개할지. 추천: 서버는 먼저 만들고, README에 주소를 적는 것은 호출 제한 뒤
4. (D10) 원하는 버전을 `deploy` 브랜치에 적기 (추천)
5. (D11) 비밀값은 서버 `.env.prod` 하나 (추천) / SOPS + age
6. 위 1~5를 반영한 본문 전체 승인

## 근거가 약한 부분
- Postgres `shared_buffers`: 2026-12-14 메모는 256MB, 이 문서의 메모리 예산은 64MB다. 2GB 서버의 목표(postgres ≤ 200MiB)에 맞춰 64MB로 시작하고, 부하 측정에서 느리면 올린다
- 메모리 실측 872MiB는 데이터가 없는 상태이고 Windows Docker Desktop에서 쟀다. 실데이터를 적재한 서버에서 다시 잰다
- 자동 스냅샷의 Terraform add-on 설정과 요금은 구현 때 확인한다. Lightsail의 VAT 별도 여부도 확인하지 않았다
- IAM `lightsail:*`만으로 이 스펙의 자원을 모두 만들 수 있는지 `plan`·`apply`에서 확인한다
- 터널이 끊겼을 때 Alloy의 재시도 시간과 이어 보내기 동작은 확인하지 않았다
- HTTP/3(`443/udp`)은 열어 두었지만 필요성은 확인하지 않았다. T3 방화벽에서 443/udp를 함께 열지 정한다
- GHCR 무료 정책은 "현재"이고 바뀔 수 있다(1개월 전 공지)
- 이 문서는 저장소가 비공개라 브랜치 보호를 못 쓴다고 보고 test 재사용 잡을 골랐다. 실제 저장소는 공개이므로 T2에서 브랜치 보호로 대신할 수 있는지 다시 본다

## 확인 기록
### 2026-12-24 T1 (개발 컨테이너, Docker 29.10, compose v5.8)
- 정적 검사 6개 통과: `sh infra/compose_check.sh --prod`, `sh infra/compose_check_test.sh` (jq 1.7, 1.8.1)
- 앱 이미지 3개를 스텁(HTTP 200만 주는 파이썬 서버)으로 바꾸고 도메인을 `localhost`로 두어 `compose.sh up -d --no-build --wait`를 실행했다. Postgres·Redis·Kong·nginx·Caddy는 실제 이미지다
  - `http://api.localhost/map/` 308 → https, `https://api.localhost/map/`과 `/api/v1/places/recommend` 200 (Caddy 로컬 인증서)
  - 다른 호스트 이름은 80·443 모두 응답 없이 끊김, 9000 접속 실패, 공개 포트는 caddy 80·443뿐
  - 유휴 메모리: gateway 120MiB(워커 1), postgres 28MiB(데이터 없음), caddy 16MiB, web 5MiB, redis 4MiB
- 확인하지 않은 것: Let's Encrypt 실제 발급, 실제 앱 이미지의 메모리와 `mem_limit` 적정성 (T4 서버 실기동에서 본다)
