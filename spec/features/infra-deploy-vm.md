# 운영 배포 (VM 1대 + Docker Compose)

- 서비스: infra (compose, CI/CD, 서버 스크립트), gateway·web 설정 일부 / 관련 단계: 출시 트랙 R2 ([app-store-release-roadmap.md](../plan/app-store-release-roadmap.md)) (2~3일)
- 상태: **보류 초안** (2026-12-08 사용자: 방향 동의 — 결정 1, 3~6, 8~12 추천안. 단 서버 작업은 로컬에서 앱·백엔드를 다 만든 뒤 시작한다. 그때 Terraform으로 진행하며 도메인(2)·알림 수신처(7)와 본문 승인을 받는다). 배포 트리거: `main` 병합 시 운영 배포, `develop`은 CI(테스트·빌드)만, release 브랜치는 1인 프로젝트라 만들지 않고 `develop` → `main` PR로 출시
- **2026-12-09 반영 필요**: 이벤트 전달을 Redis Streams로 전환([infra-redis-streams-events.md](infra-redis-streams-events.md))해 kafka 컨테이너가 없어진다. 배포 작업 때 메모리 예산의 kafka 행·그림·포트·백업 문구를 지우고, Redis `maxmemory`를 둔다면 `volatile-lru`만(스트림·모델 키 TTL 금지, 결정 7)으로 다시 정한다
- 작성: 2026-12-08 (기획자)
- 사용자 결정(2026-12-08, 이 문서의 전제): k8s 없이 **VM 1대 + Docker Compose**, 메모리 8GB급. 클라우드는 NCP와 AWS Lightsail(서울) 중 고른다 (결정 D1)
- **팀장 수정 (2026-12-08, 사용자 방향)**: 아래 "2단계 구성"이 이 문서의 상위 전제다. Terraform 필수, 클라우드는 **AWS Lightsail 서울 2GB(US$12) + 메모리 다이어트, 안 되면 4GB**(같은 날 사용자: 오라클 제외, "최대한 무료에 가깝게"). Lightsail은 IPv4 리눅스 $5·$7·$12 번들에 첫 인스턴스부터 3개월 무료(한시 제공, [Lightsail 요금](https://aws.amazon.com/lightsail/pricing), 2026-12-08 확인) → $12 번들이 무료 대상, $24(4GB)는 아님. 본문의 8GB 전제는 아래 "메모리 예산"으로 대체한다
- 선행: [infra-runtime-hardening.md](infra-runtime-hardening.md) (Redis 영속·127.0.0.1 바인딩·로그 로테이션이 기본 compose에 들어가 있어야 한다)

## 2단계 구성 (팀장 수정, 2026-12-08)
| 단계 | 기간 | 어디서 | 공개 범위 | 비용 |
|---|---|---|---|---|
| S1 개발·앱 개발 | 지금 ~ 심사 제출 전 | 개발 맥의 compose 그대로 | **Tailscale Serve**(내 tailnet 기기만, 폰 실기기 테스트). 짧은 외부 시연만 Funnel(`https://<기기>.<tailnet>.ts.net`, 포트 443) | 0원 |
| S2 운영 | 심사 제출 1~2주 전부터 상시 | Lightsail 서울 2GB 1대, **Terraform으로 생성** | 공개 도메인 + HTTPS | 첫 3개월 0원, 이후 US$12/월 ≈ 1.9만 원(VAT 포함 추정). 3개월 무료는 첫 인스턴스 생성 시점부터라 **심사 제출 약 2주 전에 만든다** |

- S1은 운영 서버가 아니다: 맥 잠자기·재부팅·가정 회선에 묶이고 Funnel은 사용자 도메인을 못 붙인다. 앱 심사·출시용 주소로 쓰지 않는다
- S1 작업: `infra/tailscale/README.md`(Serve·Funnel 명령, 네이버 지도 Web 서비스 URL에 `ts.net` 주소 추가), 앱 개발용 API 주소 설정 방법. 코드 변경 없음
- S2 작업: 이 문서의 나머지 전부 + 아래 Terraform

### Terraform (S2, 필수)
- `infra/terraform/` (신규): 서버(인스턴스), 방화벽(22는 운영자 IP만, 80/443 공개), 고정 공인 IP, (선택) DNS 레코드. 상태 파일(`*.tfstate`)과 변수 파일(`*.tfvars`)은 커밋하지 않는다(gitignore), 비밀값은 환경변수로
- 클라우드: **AWS Lightsail 서울 2GB 번들**(x86, US$12, 3개월 무료 대상). Terraform `aws_lightsail_instance`·`aws_lightsail_static_ip`·`aws_lightsail_instance_public_ports`. x86이라 멀티 아키텍처 빌드는 하지 않는다 (amd64만)
- 2GB가 측정상 모자라면(아래 메모리 예산 초과·OOM) 4GB 번들(US$24, 무료 대상 아님)로 Terraform 변수 하나만 바꿔 올린다
- 스왑 파일 2GB를 부트스트랩에서 만든다 (2GB 번들의 OOM 완충, 상시 스왑 사용량은 확인 기록에 남긴다)
- 비용 0원 유지 규칙: ALB·NAT 게이트웨이·RDS·ElastiCache·MSK·Route 53 호스팅 영역·ECR·CloudWatch 로그를 쓰지 않는다 (DNS는 레지스트라 기본, 이미지는 GHCR, 백업은 Lightsail 객체 스토리지 5GB 번들(12개월 무료)). AWS Budgets 알림을 월 US$15에 건다
- AWS 신규 가입 크레딧(가입 시 $100, 활동 시 최대 $100 추가, 6개월 또는 소진 시 종료, [AWS 공지](https://aws.amazon.com/about-aws/whats-new/2025/07/aws-free-tier-credits-month-free-plan))이 Lightsail에 쓰이는지는 미확인 — 계정 만들 때 콘솔에서 확인

### 메모리 예산 (S2, 2GB 서버 + 스왑 2GB. 앱 합계 1.5GiB 이하 목표)
| 컨테이너 | 운영 설정 (`docker-compose.prod.yml`) | 목표 |
|---|---|---|
| place (JVM) | `-Xmx256m`, `-XX:MaxMetaspaceSize=128m`, `-XX:+UseSerialGC`, Hikari 풀 5 | ≤ 400MiB |
| kafka | `KAFKA_HEAP_OPTS=-Xmx192m -Xms192m` | ≤ 320MiB |
| gateway (Kong) | 워커 1 | ≤ 130MiB |
| postgres | `shared_buffers=64MB`, `max_connections=40` | ≤ 200MiB |
| redis | `maxmemory 128mb` (모델 벡터가 들어가는지 측정, 넘으면 상향) | ≤ 150MiB |
| auth, recommend, recommend-worker, web, caddy | 기본 (uvicorn 워커 1) | 합계 ≤ 350MiB |
| obs (Loki·Grafana·Prometheus·Alloy) | **운영 서버에서 기본으로 띄우지 않는다.** 필요할 때만 `--profile obs` (+약 0.5GB) | 평소 0 |

- 인수 조건: 부트스트랩 직후와 k6 가벼운 부하(VU 10, 1분) 중 `docker stats` 합계 ≤ 1.5GiB, OOM 재시작 0회. 2GB에서 실패하면 4GB로 올리고 그 측정값을 남긴다. 결과를 "확인 기록"에 남긴다. 기본 개발 compose 값은 바꾸지 않는다 (운영 override에서만)

### 버린 대안: PaaS (2026-12-08 사용자 질문)
- App Runner·Render·Railway·Fly.io 같은 PaaS는 **서비스 1개 단위 과금**이라 우리 구성(auth·place·recommend·worker·gateway·web 6개 + Postgres(PostGIS)·Redis·Kafka)을 올리면 서비스마다 요금이 붙고, 관리형 DB·Redis·Kafka(MSK 등)가 각각 VM 한 대 값보다 비싸다. 백엔드 1개짜리 앱에는 맞지만 MSA 구성에는 VM 1대가 가장 싸다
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
- 정기 재학습(크론 학습): 부트스트랩 때 1회만. 출시 후 과제(로드맵 R5)

## 전체 그림

```mermaid
flowchart LR
  Dev[개발자 PR → main 병합] --> GA[GitHub Actions<br/>테스트 → 이미지 빌드]
  GA -->|push| GHCR[(GHCR<br/>tastile-auth/place/recommend:sha)]
  GA -->|SSH: deploy.sh sha| VM
  subgraph VM[VM 1대 · Docker Compose]
    Caddy[caddy :80/:443] --> GW[gateway:8000]
    GW --> WEB[web] & AUTH[auth] & PLACE[place]
    PLACE --> REC[recommend] & K[(kafka)]
    K --> WK[recommend-worker]
    PG[(postgres 127.0.0.1)]
    RD[(redis 127.0.0.1, AOF)]
    OBS[obs: loki/alloy/prometheus/grafana 127.0.0.1]
  end
  VM -->|매일 pg_dump| OS[(객체 스토리지 7일)]
  U[외부 업타임 체크] -->|HTTPS| Caddy
  Me[운영자] -->|SSH 터널 :3000| OBS
```

## 동작

### 1. 서버 준비 (사람이 한 번, README "운영" 절에 절차로)
- OS: Ubuntu 24.04 LTS x86_64. 설치: Docker Engine + compose 플러그인(v2.24 이상, `!reset` 태그 필요), git, uv, jq
- SSH: 키 인증만(비밀번호 로그인 끔). 배포용 사용자 `deploy`(docker 그룹). 클라우드 방화벽은 22·80·443만 허용
- Docker는 `ufw` 규칙을 우회해 공개 포트를 연다. 그래서 공개 여부는 **compose 포트 바인딩**(127.0.0.1)과 **클라우드 방화벽** 두 겹으로 막고, `ufw`에 의존하지 않는다
- 저장소: `/srv/tastile`에 git clone (compose 파일, `gateway/`, `web/`, `infra/` 설정을 bind mount로 쓰므로 체크아웃이 필요하다). 배포 때는 특정 커밋으로 `checkout --detach`
- DNS: `api.<도메인>` A 레코드 → 서버 고정 공인 IP

### 2. 운영 compose override (`docker-compose.prod.yml`, 신규)
기본 `docker-compose.yml` 위에 얹는다. 서버에서는 항상 래퍼 `infra/deploy/compose.sh`(신규)로 부른다: `docker compose -f docker-compose.yml -f docker-compose.prod.yml --env-file .env.prod --profile app --profile obs "$@"`. (환경변수 `COMPOSE_FILE`·`COMPOSE_PROFILES`가 `--env-file`에서 읽히는지에 기대지 않기 위해)

| 대상 | 운영 값 |
|---|---|
| auth, place, recommend, recommend-worker | `image: ghcr.io/llama-w/tastile-<auth\|place\|recommend>:${IMAGE_TAG:?}` (worker는 recommend 이미지). 서버는 빌드하지 않는다 (`up --no-build`) |
| 오래 도는 서비스 전부 | `restart: unless-stopped` (개발 compose에는 없음, 하드닝 결정 3) |
| gateway | `ports: !reset []` (9000 비공개). compose는 override의 `ports`를 **덮어쓰지 않고 합치므로** `!reset`이 필요하다 |
| caddy (신규, 인프라 컨테이너. 서비스 4개 상한과 무관, web과 같은 취급) | `caddy:2.10-alpine`(구현 시 최신 2.x 고정 태그 확인), 포트 `80:80`, `443:443`, `443:443/udp`, `infra/deploy/Caddyfile` 마운트, 볼륨 `caddydata:/data`(인증서), `caddyconfig:/config`. `depends_on: gateway(service_healthy)` |
| Caddyfile | `api.{$TASTILE_DOMAIN} { reverse_proxy gateway:8000 }` + `email {$ACME_EMAIL}`. 그 밖의 호스트 이름은 응답하지 않음 |
| grafana | `GF_AUTH_ANONYMOUS_ENABLED: "false"`, `GF_AUTH_DISABLE_LOGIN_FORM: "false"`, `GF_SECURITY_ADMIN_PASSWORD: ${GRAFANA_ADMIN_PASSWORD:?}`. 포트는 기본의 `127.0.0.1:3000` 그대로 |
| postgres, redis, auth 8000, recommend 8001, place 8080, kafka 9094, prometheus, alloy | 기본 compose의 `127.0.0.1` 바인딩 유지 (서버 안에서 `data/` 도구·디버깅용, 외부 비공개) |
| web | `NAVER_MAP_CLIENT_ID`는 `.env.prod`에서 |
| k6 (`loadtest` profile) | 운영에서 켜지 않는다 |

- `.env.prod`(서버에만, 권한 600, 커밋 금지): `POSTGRES_USER`, `POSTGRES_PASSWORD`(무작위 32자), `IMAGE_TAG`, `TASTILE_DOMAIN`, `ACME_EMAIL`, `GRAFANA_ADMIN_PASSWORD`, `NAVER_MAP_CLIENT_ID`, 백업 버킷 접근 키. 저장소에는 값이 빈 `.env.prod.example`만 둔다 (CLAUDE.md 9번 규칙과 같은 방식)
- 개발용 기본값 제거: `postgres/postgres`는 `.env.prod`에서 무작위 값으로 대체. 기본 compose에서 `${...:-기본값}`로 남는 것은 `PLACE_VIRTUAL_THREADS`(false)와 `NAVER_MAP_CLIENT_ID`(빈 값)뿐이고, 운영 검사(아래)가 `NAVER_MAP_CLIENT_ID`가 비어 있으면 실패시킨다
- JWT 키쌍: 서버에서 `seoul_restaurant_recsys_auth/.keys/`에 생성(부트스트랩). 기본 compose의 마운트 경로를 그대로 쓴다. 이미지·저장소에 들어가지 않는다
- `infra/compose_check.sh`(하드닝 스펙) 확장: `--prod` 옵션이면 두 파일 + `.env.prod.example`(검사용 더미 값 주입)로 `config`를 만들어 (a) `0.0.0.0` 공개 포트가 caddy의 80·443뿐 (b) 앱 서비스에 `build`가 아닌 `image`가 있고 태그가 `latest`가 아니다 (c) 오래 도는 서비스 전부 `restart: unless-stopped` (d) grafana 익명 접근 꺼짐을 검사한다

### 3. 부트스트랩 (`infra/deploy/bootstrap.sh`, 신규. 빈 서버 → 추천까지 한 번에)
서버의 `/srv/tastile`에서 `deploy` 사용자가 실행한다. **다시 실행해도 안전**(이미 된 단계는 건너뜀)해야 한다.

| 단계 | 동작 | 건너뛰는 조건 |
|---|---|---|
| 0 사전 점검 | docker·compose 버전(≥2.24), uv, jq, DNS(`api.<도메인>`이 이 서버 IP로 풀리는지) 확인. 실패 시 무엇이 없는지 출력하고 종료 1 | — |
| 1 비밀값 | `.env.prod`가 없으면 `.env.prod.example`을 복사하고 무작위 값(`openssl rand`)으로 `POSTGRES_PASSWORD`·`GRAFANA_ADMIN_PASSWORD`를 채운 뒤, 사람이 넣어야 할 빈 값(`TASTILE_DOMAIN`, `ACME_EMAIL`, `NAVER_MAP_CLIENT_ID`, 버킷 키, `IMAGE_TAG`)을 나열하고 종료 1. 권한 600 | `.env.prod`가 있고 필수 값이 다 차 있음 |
| 2 JWT 키 | `(cd seoul_restaurant_recsys_auth && uv run python -m scripts.generate_dev_keys)` (기존 스크립트 재사용. 이름은 dev지만 RSA 2048 PEM을 만드는 같은 일) | `.keys/private.pem`·`public.pem` 존재 |
| 3 기동 | GHCR 로그인(읽기 전용 토큰, 결정 D3) → `compose.sh pull` → `compose.sh up -d --no-build --wait` | — (멱등) |
| 4 음식점 적재 | `data/raw/`에 SEMAS CSV가 있으면 `semas`, 없으면 오류(운영은 실데이터만, 결정 D6). CSV는 사람이 `scp`로 올린다(약 302MB) | `place.restaurant` 행 수 > 0 |
| 5 합성 유저·이벤트 | `sim_users --users 10000 --seed 42 --end <전날>` | `rc.interaction` 행 수 > 0 |
| 6 학습 | `compose.sh run --rm recommend python -m app.adapter.inbound.batch train` | Redis `rc:model:current` 존재 (`--retrain`이면 강제) |
| 7 확인 | `https://api.<도메인>/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=10` 200, `/map/` 200, 서버 안에서 `issue_dev_token --sub 1000000`으로 만든 토큰의 `strategy=als` | — |

- `data/` 도구는 지금처럼 **서버 호스트에서 `uv run`** 으로 `127.0.0.1:5432`에 붙는다(하드닝 스펙의 바인딩 덕에 외부 비공개). DB 접속값은 `.env.prod`의 `POSTGRES_*`를 export해서 넘긴다

### 4. CI/CD (`.github/workflows/deploy.yml`, 신규)
- 트리거: `main` push (결정 D5) + `workflow_dispatch`(입력: 배포할 커밋 SHA, 롤백용)
- `concurrency: deploy-prod` (동시 배포 금지, 진행 중 취소하지 않음)
- 잡 순서:
  1. **test**: 기존 `ci-place.yml`·`ci-python.yml`을 `workflow_call`로 재사용해 같은 커밋에서 다시 돌린다 (두 파일에 `on: workflow_call` 한 줄 추가). 비공개 저장소의 무료 플랜이라 브랜치 보호로 "CI 통과한 것만 main"을 강제할 수 없기 때문
  2. **build**: `docker/build-push-action`으로 auth·place·recommend 3개 이미지를 `linux/amd64`로 빌드, `ghcr.io/llama-w/tastile-<svc>:<커밋 SHA>` push. 레이어 캐시는 `type=gha`
  3. **deploy**: GitHub Environment `production`(secret: `DEPLOY_SSH_KEY`, `DEPLOY_HOST`, `DEPLOY_KNOWN_HOSTS`)으로 SSH → `/srv/tastile/infra/deploy/deploy.sh <SHA>`
- `infra/deploy/deploy.sh <sha>` (서버): `git fetch` → `git checkout --detach <sha>` → `.env.prod`의 `IMAGE_TAG` 갱신 → `compose.sh pull` → `compose.sh up -d --no-build --wait` (타임아웃 5분) → 공개 URL 확인 1회. 실패하면 종료 1(워크플로 실패 = 알림). 직전 SHA를 `.deploy/previous`에 남긴다
- 롤백: `workflow_dispatch`에 이전 SHA를 넣어 다시 배포. 마이그레이션(Flyway·Alembic)은 앞으로만 가므로 **스키마를 바꾼 배포의 롤백은 백업 복구가 필요할 수 있다** (README에 경고 한 줄)
- 이미지 태그는 커밋 SHA만. `latest`는 쓰지 않는다

### 5. DB 백업과 복구 리허설
- `infra/deploy/backup.sh` (서버 cron, 매일 04:00 KST): `auth`, `place`, `rc` 각각 `docker compose exec -T postgres pg_dump -Fc` → `<db>-YYYYMMDD.dump` → 객체 스토리지 업로드(S3 호환 CLI). 7일보다 오래된 객체 삭제(버킷 수명 주기 규칙이 있으면 그것, 없으면 스크립트). 실패 시 종료 1 + cron 메일 대신 로그(`/var/log/tastile-backup.log`)와 알림(아래 7)
- Redis·Kafka·Loki는 백업하지 않는다: 모델은 재학습(부트스트랩 6단계 `--retrain`)으로, Kafka 이벤트는 이미 `rc.interaction`에 저장된 뒤라 복구 대상이 아니다
- `infra/deploy/restore.sh <날짜> [--target scratch|prod]`: 기본 `scratch`는 운영과 별개인 임시 PostGIS 컨테이너(`docker run --rm`, 다른 포트·이름)를 띄워 세 DB를 `pg_restore`하고 표별 행 수를 운영과 비교해 출력. `prod`는 앱 컨테이너를 멈추고 운영 DB를 덮어쓴 뒤 다시 기동(확인 프롬프트)
- 리허설 1회(인수 조건): `scratch` 복구로 행 수 일치 확인. 운영 덮어쓰기 리허설은 하지 않는다

### 6. 운영에서 관측 (obs)
- 서버에서 `obs` profile을 켠다. 포트는 모두 `127.0.0.1`이라 접속은 SSH 터널: `ssh -L 3000:127.0.0.1:3000 deploy@<서버>` → `http://localhost:3000/d/tastile`
- Grafana는 운영에서 익명 끄고 admin 로그인(비밀번호는 `.env.prod`). Loki 보관 7일은 이미 설정됨(`infra/observability/loki/config.yaml` `retention_period: 168h`)
- 메모리 확인: 전체 기동(app + obs) 뒤 `docker stats --no-stream` 합계를 README에 기록

### 7. 알림
- 외부 업타임 체크(무료 서비스, 5분 주기) → `https://api.<도메인>/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=1` 200 기대. 로드맵의 `/api/v1/meta/app`은 R1에서 생기므로, 그 전까지는 인증 없이 gateway·place·DB를 모두 지나는 이 경로를 쓴다
- GitHub Actions 배포 실패: GitHub 기본 이메일 알림
- 백업 실패: `backup.sh` 실패 시 같은 수신처로 통지 (수신처 결정 D7: 이메일이면 업타임 서비스와 같은 주소, 디스코드면 웹훅 `curl`)
- Grafana 알림 2개(5xx 비율, worker `review event skipped` 급증)는 로드맵에 있으나 **밀리면 뒤로** 항목이다

### 8. 네이버 지도
- NCP 콘솔 > Maps > 앱 > Web 서비스 URL에 `https://api.<도메인>` 추가 (포트 없음). 개발용 `http://localhost:9000`은 유지
- 같은 Client ID를 개발·운영에 함께 쓴다 (결정 D8)

## API
없음. `contracts/` 변경 없음. 공개 진입점 주소만 바뀐다 (맨 앞 목록).

## 인수 조건

### 정적 검사 (Docker 데몬 불필요, CI에서 실행)
- [ ] Given `docker-compose.prod.yml`과 `.env.prod.example` When `sh infra/compose_check.sh --prod`를 실행하면 Then 종료 코드 0이다
- [ ] Given gateway의 `ports: !reset []`를 지운 임시 사본 When `--prod` 검사하면 Then 종료 코드 1이고 메시지에 `gateway`와 `9000`이 있다
- [ ] Given 한 앱 서비스의 이미지 태그를 `latest`로 바꾼 임시 사본 When 검사하면 Then 종료 코드 1이다
- [ ] Given grafana `GF_AUTH_ANONYMOUS_ENABLED`를 `"true"`로 바꾼 임시 사본 When 검사하면 Then 종료 코드 1이다
- [ ] Given 저장소 When `git ls-files | grep -E '^\.env\.prod$|\.pem$'`을 실행하면 Then 출력이 없다

### 스크립트 단위 (Docker 없이, `bats` 또는 sh 테스트. 외부 명령은 PATH 앞에 둔 가짜 스크립트로 대체)
- [ ] Given `.env.prod`가 없는 디렉터리 When `bootstrap.sh`를 실행하면 Then `.env.prod`가 권한 600으로 생기고 `POSTGRES_PASSWORD`가 32자 이상 무작위 값이며, 빈 필수 값 이름(`TASTILE_DOMAIN` 등)을 출력하고 종료 코드 1이다
- [ ] Given 필수 값이 다 찬 `.env.prod`와 이미 있는 `.keys/*.pem` When `bootstrap.sh`의 키 단계를 실행하면 Then 키 생성 명령이 호출되지 않는다 (가짜 `uv`의 호출 기록이 비어 있음)
- [ ] Given 가짜 `docker`가 `rc:model:current`를 돌려주도록 설정 When 학습 단계를 실행하면 Then `batch train`이 호출되지 않고, `--retrain`이면 호출된다
- [ ] Given `deploy.sh abc123` When 가짜 `docker compose up --wait`가 실패하면 Then 종료 코드 1이고 `.env.prod`의 `IMAGE_TAG`는 `abc123`, `.deploy/previous`는 이전 SHA다
- [ ] Given 날짜가 다른 dump 객체 9개(가짜 S3 CLI 목록) When `backup.sh`의 정리 단계를 실행하면 Then 7일보다 오래된 2개만 삭제 호출된다

### 서버 실기동 (운영 서버, 1회 확인 후 결과를 이 문서 "확인 기록"에 남긴다)
- [ ] Given 준비(1절)만 된 빈 서버와 채워진 `.env.prod`, 업로드된 SEMAS CSV When `bootstrap.sh`를 실행하면 Then 종료 코드 0이고 7단계 확인이 모두 통과한다
- [ ] Given 부트스트랩이 끝난 서버 When `bootstrap.sh`를 한 번 더 실행하면 Then 적재·학습 단계를 건너뛰었다는 메시지가 나오고 종료 코드 0이며 `rc:model:current`가 바뀌지 않는다
- [ ] Given 운영 서버 When 외부 PC에서 `curl -sI http://api.<도메인>/map/`를 실행하면 Then `308`이고 `Location`이 `https://`로 시작한다
- [ ] Given 운영 서버 When 외부 PC에서 `curl -s "https://api.<도메인>/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=10"`를 실행하면 Then 200, `strategy=popularity`, 인증서 검증 오류가 없다 (`curl`의 기본 검증, `openssl s_client`로 TLS 1.2 이상)
- [ ] Given 서버 안에서 발급한 합성 유저 개발 토큰 When 같은 경로를 `Authorization: Bearer`로 호출하면 Then `strategy=als`다
- [ ] Given 운영 서버 When 외부 PC에서 `nc -z -w 3 <서버 IP>` 로 9000, 5432, 6379, 8080, 3000, 9094를 각각 시도하면 Then 전부 실패하고, 80·443만 성공한다
- [ ] Given 브라우저 When `https://api.<도메인>/map/`을 열면 Then 네이버 지도가 인증 오류 없이 그려지고 추천 핀이 보인다
- [ ] Given SSH 터널 When `http://localhost:3000`을 열면 Then 로그인 화면이 나오고(익명 아님), 로그인 후 대시보드 `tastile`에 운영 요청 로그가 보인다
- [ ] Given app + obs 전체 기동 When `docker stats --no-stream`을 보면 Then 메모리 합계가 서버 메모리의 75% 이하다 (8GB면 6GB 이하. 넘으면 결과를 기록하고 D1 재검토)

### 배포 자동화
- [ ] Given `README` 한 줄만 바꾼 PR을 main에 병합 When `deploy` 워크플로가 끝나면 Then test·build·deploy 잡이 모두 성공하고, 서버의 `.env.prod` `IMAGE_TAG`가 병합 커밋 SHA이며, `docker compose ps`의 앱 이미지 태그가 그 SHA다
- [ ] Given 테스트가 실패하는 커밋이 main에 들어간 상황(일부러 깨진 브랜치로 `workflow_dispatch` 시험) When 워크플로가 돌면 Then build·deploy 잡이 실행되지 않는다
- [ ] Given 직전 배포 SHA When `workflow_dispatch`로 그 SHA를 배포하면 Then 서버 `IMAGE_TAG`가 그 SHA로 돌아가고 공개 URL 확인이 통과한다

### 백업·복구
- [ ] Given 운영 서버 When `backup.sh`를 수동 실행하면 Then 객체 스토리지에 `auth-`, `place-`, `rc-` dump 3개가 오늘 날짜로 생긴다
- [ ] Given 그 dump When `restore.sh <오늘> --target scratch`를 실행하면 Then 임시 컨테이너의 `place.restaurant`, `rc.interaction`, `auth.users` 행 수가 운영과 같다고 출력하고 임시 컨테이너가 지워진다 (복구 리허설 1회)
- [ ] Given cron 등록 후 다음 날 When 객체 스토리지를 보면 Then 새 날짜의 dump 3개가 있다

### 문서
- [ ] Given README "운영" 절 When 처음 읽는 사람이 따라 하면 Then 서버 준비 → `.env.prod` → CSV 업로드 → `bootstrap.sh` → DNS·NCP Maps URL 등록 → 업타임 체크 등록 순서가 빠짐없이 있다 (팀장 리뷰로 확인)

## 결정 사항 (사용자 승인 필요, 번호 = 질문 번호)

### D1. 클라우드와 월 상한 — 추천(팀장 수정): **AWS Lightsail 서울 2GB(US$12, 첫 3개월 무료) + 메모리 예산, 안 되면 4GB(US$24). 월 상한 US$15(2GB) / US$30(4GB)** (기획자 원안: 8GB·10만 원. 아래 표는 8GB 기준 원안 비교)
가격 확인일: 2026-12-08. 환율은 1달러 = 1,450원으로 가정(미확인, 결정 시 당일 환율로 다시 계산).

| 항목 | AWS Lightsail 서울 (General purpose 8GB) | NCP Server Standard-g3 (2vCPU / 8GB) |
|---|---|---|
| 서버 | **US$44/월** (2 vCPU, 160GB SSD, 5TB 전송 포함, 고정 공인 IPv4 포함). 출처: [Lightsail 요금](https://aws.amazon.com/lightsail/pricing/), [Lightsail 번들 문서](https://docs.aws.amazon.com/lightsail/latest/userguide/amazon-lightsail-bundles.html) | **공식 요금표 미확인**. 제3자 집계 약 115원/시간 → 약 82,800원/월(VAT 별도, 2026-07 기준이라는 표기) — 공식 페이지 [ncloud.com 서버](https://www.ncloud.com/product/compute/server)에는 가격이 없고 [요금 계산기](https://www.ncloud.com/charge/calc/ko)는 스크립트 렌더라 읽지 못함 |
| 공인 IP | 번들에 포함 ("Static IP address" 포함) | 미확인 (검색 요약상 월 4,032원 표기가 있으나 공식 페이지 직접 확인 실패) |
| 스토리지 | 160GB 포함 (추가 블록 스토리지 US$0.10/GB-월, 불필요) | 미확인 (기본 디스크 포함 여부·추가 GB 단가) |
| 트래픽 | 5TB/월 포함 (서울은 절반 할당 리전 목록에 없음). 초과 단가는 리전별, 서울 값 미확인 | 미확인 (무료 구간·GB당 단가) |
| 백업 객체 스토리지 | Lightsail 버킷 최소 US$1/월 (5GB 저장, 25GB 전송). 7일×3 DB dump는 이 안에 들어갈 것으로 추정 | Object Storage 미확인 (소액 예상) |
| 부가세 | 한국 고객 10% 부과로 알고 있음 (미확인) | 표기 가격이 VAT 별도 (제3자 자료 기준) |
| **월 총액(추정)** | (44 + 1) × 1.1 ≈ **US$49.5 ≈ 7.2만 원** | 82,800 + 4,032 + 스토리지·트래픽 α, × 1.1 ≈ **9.6만 원 + α (미확인 항목 포함)** |
| 장점 | 고정 요금(트래픽·IP·디스크 포함이라 예측 쉬움), x86, 로드맵에서 이미 추천, AWS 경험 | 원화 결제, 국내 사업자(개인정보처리방침의 국외 이전 고지가 단순해짐), Maps와 같은 콘솔 |
| 단점 | 국외 사업자(서울 리전이라 데이터는 국내, 방침에 사업자 고지 필요), 달러 결제 | 공인 IP·디스크·트래픽이 따로 붙어 총액이 높고 예측이 어렵다. 공식 가격을 이번에 확인하지 못함 |

- **네이버 지도는 서버 위치와 무관하다**: Dynamic Map은 Client ID와 Web 서비스 URL(도메인) 등록으로만 인증한다([web-map-page.md](web-map-page.md) "프록시하지 않는다"). 서버를 NCP에 둬야 할 기술적 이유는 없다
- 버린 대안: NCP(위 표, 총액이 높고 미확인 항목이 많음), Oracle Free Tier·Hetzner·관리형 k8s(로드맵에서 이미 검토, 사용자 결정으로 VM 1대 + compose)
- 월 상한 10만 원: Lightsail 추정 7.2만 원에 환율·초과 전송 여유. 클라우드 쪽 예산 알림(AWS Budgets 등)을 이 값으로 건다

### D2. 도메인 — 추천: 새 `.com` 1개 구입, API·지도 모두 `api.<도메인>` 하나
- 레지스트라는 사용자가 고른다(가격 차이 작음, 연 약 1.5~2만 원 — 로드맵 추정값, 미확인). DNS는 레지스트라 기본 DNS로 A 레코드 1개
- 버린 대안: 루트 도메인에 지도, `api.`에 API로 나누기 — 같은 출처라 CORS가 필요 없는 지금 구조([web-map-page.md](web-map-page.md))를 깨고 인증서·Maps URL 등록이 둘이 된다

### D3. 이미지 레지스트리 — 추천: **GHCR (비공개 패키지)**
- GitHub 문서상 Container registry 저장·전송은 현재 무료(유료 전환 시 최소 1개월 전 공지). 출처: [How use of GitHub Packages is measured](https://docs.github.com/en/billing/concepts/product-billing/github-packages) (2026-12-08 확인). 저장소가 비공개라 서버는 `read:packages` 범위의 토큰으로 로그인한다
- 이미지 크기(로컬 기준 place 712MB, recommend 701MB, auth 400MB, 압축 전)는 무료 정책에서 문제없다. 정책이 바뀌면 오래된 SHA 태그 정리 워크플로를 추가한다
- 버린 대안: 서버에서 직접 빌드(레지스트리 없음, 가장 단순하지만 8GB 서버에서 Gradle·uv 빌드가 서비스 메모리와 경쟁하고 배포가 느려진다), Amazon ECR/NCP Container Registry(클라우드에 묶이고 소액이지만 유료)

### D4. TLS — 추천: **Caddy 컨테이너 + Let's Encrypt 자동 발급(HTTP-01)**
- 설정이 Caddyfile 3줄이고 갱신이 자동이다. 로드맵 R2와 같다
- 버린 대안: nginx + certbot(갱신 크론·재적재를 직접 관리), Cloudflare 프록시(도메인 DNS를 Cloudflare로 옮겨야 하고, 원본 서버 인증서 구성을 따로 해야 한다), Kong에서 TLS 종료(인증서 갱신 자동화가 없다)

### D5. 배포 트리거 — 추천: **main push 시 자동 배포 + 수동 재배포(`workflow_dispatch`)**
- Git Flow에서 `main`은 "배포 가능한 안정 버전"이다([git.md](../convention/git.md)). 로드맵 완료 기준도 "main 병합 → 자동 배포"
- 버린 대안: 태그(`v*`) push 시 배포 — 릴리스 의식이 하나 늘고, 지금 1인 운영에는 이득이 작다. 심사 기간(R4) 배포 동결은 워크플로를 잠시 끄는 것으로 한다

### D6. 운영 데이터 — 추천: **실 음식점(SEMAS CSV) + 합성 유저·이벤트로 학습한 모델**
- 로드맵 결정 13과 같다. 화면의 별점·리뷰 수는 실제 리뷰만 집계되고 합성 이벤트는 `rc`에만 있다
- 합성 음식점(`seed_restaurants`)은 운영에서 쓰지 않는다 (부트스트랩이 CSV 없으면 실패)
- 버린 대안: 합성 음식점까지 그대로(실제 지도에 가짜 가게가 뜬다), 학습 없이 인기순만(추천 서비스의 핵심이 안 보인다)

### D7. 알림 수신처 — 추천: **이메일 하나** (업타임 서비스·GitHub·백업 실패 모두 같은 주소)
- 버린 대안: 디스코드 웹훅(휴대폰 알림이 빠르지만 웹훅 URL이라는 비밀값이 하나 늘고 서비스마다 연동 방식이 다르다). 사용자가 디스코드를 평소에 더 본다면 바꾸는 것이 낫다

### D8. 네이버 지도 Client ID — 추천: 개발·운영 같은 앱(같은 Client ID)에 운영 URL 추가
- 버린 대안: 운영 전용 앱 분리(사용량 분리·키 교체가 깔끔하지만 지금 규모에서는 관리 대상만 늘어난다)

### D9. 백업 위치·보관 — 추천: 같은 클라우드의 객체 스토리지(Lightsail이면 Lightsail 버킷), 7일 보관, `pg_dump -Fc`
- 버린 대안: 클라우드 자동 디스크 스냅샷만(서버 전체 복원은 쉽지만 DB 단위 복구 리허설이 안 되고 GB당 과금), 다른 클라우드로 보내기(사업자 장애까지 대비되지만 계정·키가 하나 더 필요)

## 문서 이탈 (근거 위치)
- 기획서 §3 원칙 "쿠버네티스 배포 기준이라 Eureka, Config Server는 쓰지 않음"과 §9 "1주일 이후로 미루는 것: 쿠버네티스 배포": 첫 운영 배포는 k8s가 아니라 VM 1대 + compose다(2026-12-08 사용자 결정). 기획서 문구 정리는 팀장 몫
- [app-store-release-roadmap.md](../plan/app-store-release-roadmap.md) R2 "의존: R1(호출 제한·메타가 운영 설정에 들어감)": 이 스펙은 R1 없이도 완료되게 썼다. 업타임 체크 경로를 `/api/v1/meta/app` 대신 `/api/v1/places/recommend`로 두고, 호출 제한은 R1이 운영 override에 얹는다. **R1 전에 공개하면 가입·로그인 호출 제한 없이 열린 상태가 된다** (아래 질문 Q10)
- 로드맵 R2 표 "CI/CD: main 병합(또는 태그)": main으로 정했다(D5). "Grafana 알림 2개"는 이 스펙에서 "밀리면 뒤로"로 낮췄다
- [infra-compose-fullstack.md](infra-compose-fullstack.md) "`restart` 정책은 넣지 않는다": 개발 compose에 대한 결정이라 유지하고, 운영 override에서만 넣는다
- `infra/postgres/init.sql` 주석 "운영에서는 서비스별 롤로 분리한다": 이번 범위에서 하지 않는다(단일 계정 + 무작위 비밀번호 + 127.0.0.1). 운영 공개 후 과제로 남긴다 — 주석과 어긋난다
- 로드맵 서버 표의 Lightsail "약 US$40~45": 공식 요금은 IPv4 포함 US$44(IPv6 전용 US$40)로 확인됨. 로드맵의 "근거가 약한 부분" 중 Lightsail 가격 항목은 해소
- [web-map-page.md](web-map-page.md) "Web 서비스 URL 등록(`http://localhost:9000`)": 운영 URL을 추가한다(기존 값 유지)
- 승인된 CI 파일(`ci-place.yml`, `ci-python.yml`)에 `workflow_call` 트리거를 추가한다

## 태스크 (하루 단위)
사전(사람, 0.5일 이내, 로드맵 R0와 겹침): D1 서버 생성·고정 IP·방화벽, D2 도메인 구입·A 레코드, 서버 준비(1절), SEMAS CSV 업로드, GHCR 읽기 토큰 발급.

| 일 | 태스크 | 그날 완료 기준 |
|---|---|---|
| 1일 | T1 `docker-compose.prod.yml` + `.env.prod.example` + Caddyfile + `compose.sh` / T2 `compose_check.sh --prod` 확장(정적 인수 조건) / T3 `bootstrap.sh`(스크립트 단위 테스트 먼저) / T4 첫 배포는 이미지를 **로컬에서 빌드해 GHCR에 수동 push** 후 서버에서 부트스트랩 / T5 NCP Maps URL 등록 | 외부에서 `https://api.<도메인>` 추천 200·지도 표시·포트 차단 확인 |
| 2일 | T6 `deploy.yml`(test 재사용 → build → deploy) + `deploy.sh` / T7 `backup.sh`·`restore.sh` + cron + 복구 리허설 | main 병합 → 자동 배포 성공, 롤백 1회, scratch 복구 행 수 일치 |
| 3일 | T8 운영 obs(Grafana 로그인, SSH 터널, `docker stats` 기록) / T9 업타임 체크·알림 수신처 연결 / T10 README "운영" 절, 이 문서 확인 기록 / T11 (여유 시) Grafana 알림 2개 | 로드맵 R2 완료 기준 3개 충족 + 알림 수신 시험 1회 |

### 밀리면 뒤로 (먼저 빼는 순서)
1. Grafana 알림 2개 (T11) — 외부 업타임 체크로 "죽었는지"는 잡힌다
2. 운영 obs 스택 (T8) — 서버에서 `docker compose logs`로 대신. 메모리 여유도 생긴다
3. `deploy.yml`의 test 재사용 잡 — PR CI만 믿고 build·deploy만 둔다 (무료 비공개 저장소라 강제는 안 됨을 감수)
4. 백업 cron 자동화 — 수동 `backup.sh` + 리허설만 (리허설 자체는 빼지 않는다)

**빼지 않는 것**: HTTPS 공개 진입점, 부트스트랩 스크립트, main → 자동 배포, 백업 복구 리허설 1회 (로드맵 R2 완료 기준).

## 사용자 승인 질문
1. (D1) 클라우드: AWS Lightsail 서울 2GB(첫 3개월 0원 → US$12 ≈ 1.9만 원) + 메모리 다이어트·스왑, 측정상 모자라면 4GB(US$24). 서버는 심사 약 2주 전에 생성. NCP·오라클·PaaS 제외
2. (D2) 도메인: 이름과 레지스트라. `api.<도메인>` 하나로 API·지도 모두 서빙
3. (D3) 이미지 레지스트리: GHCR 비공개
4. (D4) TLS: Caddy 자동 인증서
5. (D5) 배포 트리거: main push 자동 + 수동 재배포
6. (D6) 운영 데이터: 실 음식점 CSV + 합성 학습 데이터, 합성 음식점 금지
7. (D7) 알림 수신처: 이메일 / 디스코드
8. (D8) 네이버 지도 Client ID 개발·운영 공용
9. (D9) 백업: 같은 클라우드 객체 스토리지, 7일
10. (팀장 추가) 2단계 구성: 지금은 로컬 + Tailscale Serve(S1), 심사 1~2주 전 클라우드 VM(S2)
11. (팀장 추가) Terraform 필수 (Lightsail 리소스), 이미지는 amd64만
12. (팀장 추가) 운영 메모리 예산: 앱 합계 1.5GiB 이하(+스왑 2GB), obs는 운영에서 평소 끔, 유료 관리형 서비스(ALB·RDS·MSK 등) 사용 금지
10. R1(호출 제한·탈퇴) 전에 운영 URL을 공개해도 되는지. 안 된다면 R2를 끝내 두고 업타임 체크 외에는 URL을 알리지 않는 것으로 할지 (추천: 공개는 R1 이후, R2 작업 자체는 먼저 해도 됨)
11. 기획서 §3·§9의 "쿠버네티스 배포" 문구를 "VM 1대 + compose로 출시, k8s는 출시 후"로 고칠지 (팀장 수정)

## 근거가 약한 부분
- **NCP 가격은 공식 확인 실패**: 요금 페이지 두 곳은 404, 서버 상품 페이지에는 가격이 없고, 계산기는 스크립트 렌더다. 서버 82,800원은 제3자 집계값, 공인 IP 4,032원은 검색 요약값이다. NCP를 고려한다면 사용자가 콘솔 계산기에서 Standard-g3 2vCPU/8GB + 공인 IP + 디스크 + 아웃바운드를 넣어 확인해야 한다
- Lightsail: 공식 페이지에 리전별 번들 가격 차이가 표시되지 않아 서울도 US$44로 보았다. 서울 초과 전송 단가, 한국 고객 VAT 10% 부과는 확인하지 않았다. 환율 1,450원은 가정
- 8GB에서 app + obs가 75% 안에 드는지는 로드맵의 로컬 측정(Kong 약 180MiB로 줄인 뒤)에 기댄 추정이다. 서버 `docker stats`로 확인하는 인수 조건을 넣었다
- `docker compose` override의 `ports` 병합 규칙과 `!reset` 태그(v2.24+) 동작은 기억에 근거한다. T2 정적 검사로 바로 드러난다
- Caddy 이미지 고정 태그(`2.10-alpine`)와 HTTP/3(`443/udp`) 필요성은 구현 시 확인
- GHCR 무료 정책은 "현재"이고 바뀔 수 있다(1개월 전 공지)
- 비공개 저장소 무료 플랜에서 브랜치 보호를 못 쓴다는 판단은 GitHub 요금제 기억에 근거한다. 사용 가능하면 test 재사용 잡 대신 브랜치 보호가 더 단순하다
- 부트스트랩 5단계 합성 이벤트 `--end`를 "전날"로 둔 것은 학습 데이터 시점을 운영일에 맞추려는 의도이며, `sim_users`의 `--end` 의미(마지막 이벤트 날짜)가 맞는지 구현 시 확인
