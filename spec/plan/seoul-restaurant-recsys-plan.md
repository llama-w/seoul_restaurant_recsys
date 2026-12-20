# Tastile — 서울 음식점 개인화 추천 서비스 기획서

지도 화면 기준으로 유저 취향에 맞는 서울 음식점을 추천하는 폴리글랏 MSA 백엔드 프로젝트.
1주일 MVP 제작 후 포트폴리오로 정리하는 것이 목표.

> 프로젝트명 **Tastile** = taste + tile. 취향(taste) 기반 추천과 지도 타일(tile) 단위 캐싱이라는 두 핵심 설계를 이름에 담음.
> 다른 후보: **Pinbite**(지도 핀 + 한 입), **한입지도**(한글 서비스명), **Matzip-Lens**(화면 안의 맛집을 본다는 의미)

## 1. 프로젝트 위치

추천 특화 포트폴리오 3개 묶음의 세 번째 프로젝트.

| | 1. MBTI+직무 매칭 | 2. ezgg | 3. 본 프로젝트 |
|---|---|---|---|
| 추천 대상 | 유저 ↔ 유저 | 유저 ↔ 유저 | 유저 → 아이템(음식점) |
| 방식 | k-means, 거리 기반 | 임베딩, 벡터 검색 | 협업 필터링 + 2단계 추천 |
| 데이터 | 설문형 프로필 | 게임 API 로그 | 행동 로그 + 공간 데이터 |
| 평가 | 없음 | 없음 | 오프라인 평가 수치 |

흐름: 프로필 기반 → 임베딩 기반 → 행동 기반 + 평가 + 공간 검색.

## 2. 핵심 기능

- 지도 화면(bbox) 안의 음식점을 유저 취향 순으로 추천
- 리뷰/클릭 이벤트를 받아 유저 취향 벡터 갱신
- 신규 유저(기록 없음)는 인기순으로 폴백
- 추천 서비스 장애 시 인기순으로 대체 응답
- 회원가입/로그인 (JWT)

## 3. 아키텍처

```mermaid
flowchart LR
  C[지도 페이지<br/>네이버 지도 JS v3] --> GW[gateway: Kong]
  GW -->|/map| WEB[web: nginx 정적]
  GW --> AUTH[auth: FastAPI]
  GW --> PLACE[place: Kotlin/Spring]
  PLACE -->|후보 정렬 요청| REC[recommend-api: FastAPI]
  PLACE -->|리뷰/클릭 이벤트| K[(Redis Streams)]
  K --> W[recommend-worker: Python]
  AUTH --> DB1[(auth DB)]
  PLACE --> DB2[(place DB + PostGIS)]
  W --> DB3[(이벤트 저장소)]
  W --> R[(Redis: 벡터/캐시)]
  REC --> R
  B[학습 배치] --> R
  DB3 --> B
```

| 서비스 | 역할 | 스택 | 분리 이유 |
|---|---|---|---|
| gateway | 라우팅, JWT 검증, 호출 제한 | Kong | 인증 검사를 한 곳에서 처리 |
| web (인프라) | 지도 페이지 정적 서빙 (`/map` 뒤, 네이버 지도 Client ID를 기동 시 `config.js`로 주입). 서비스 4개 상한에 넣지 않는다 | nginx | API와 같은 출처라 CORS 불필요 ([web-map-page](../features/web-map-page.md)) |
| auth | 가입, 로그인, 토큰 발급/갱신 | Python + FastAPI | 전 서비스 공통 의존 |
| place | 음식점 조회, 화면 기준 공간 검색, 리뷰 등록 | Kotlin 2.3 + Spring Boot 4.1 (Java 25), PostGIS | 서비스 본체 |
| recommend | 후보 정렬(api), 이벤트 소비와 벡터 갱신(worker), 학습 배치 | Python + FastAPI | 언어와 부하 특성이 다름 |

원칙:

- DB는 서비스별로 분리: Postgres 인스턴스 1개 안에 서비스별 데이터베이스(`auth`, `place`, `rc`). 다른 서비스 DB 직접 조회/조인 금지. 인스턴스 분리는 접속 URL 변경만으로 가능하게 유지
- JWT는 게이트웨이에서 검증, 내부 서비스는 헤더(`X-User-Id`)로 유저 식별
- 쿠버네티스 배포 기준이라 Eureka, Config Server는 쓰지 않음
- 서비스는 4개가 상한. 더 쪼개지 않음 (recommend의 api/worker는 같은 코드베이스의 실행 단위 2개)

### 3.1 언어 선택 기준

"서비스 특성에 맞는 언어를 고른다"가 원칙. Django는 쓰지 않고 파이썬 쪽은 FastAPI로 통일.

| 서비스 | 언어 | 선택 이유 |
|---|---|---|
| place | Kotlin + Spring | 트랜잭션, 공간 쿼리, 서킷 브레이커(Resilience4j), Kafka 발행 등 프레임워크 지원이 가장 필요한 본체 |
| auth | Python + FastAPI | 엔드포인트 3개의 단순 CRUD. 코틀린 학습 부담을 place 하나로 줄이고 5일차 일정을 단축 |
| recommend | Python + FastAPI | numpy, `implicit` 등 추천/수치 연산 생태계 |

파이썬 서비스 공통 스택:

- FastAPI + Pydantic v2, SQLAlchemy 2.0(async) + asyncpg, Alembic
- 패키지 관리 `uv`, 린트/포맷 `ruff`, 테스트 `pytest`
- auth: `PyJWT`(RS256), `argon2-cffi`(비밀번호 해시)
- recommend: `numpy`, `implicit`, `redis-py`

로컬 환경은 `uv`로 관리 (conda 미사용). 가상환경이 각 서비스 폴더의 `.venv`에 생겨서 프로젝트 폴더만 지우면 같이 정리됨.
Python 서비스는 라이브러리가 아니라 앱이므로 `app/` 레이아웃을 쓰고, `pyproject.toml`에 `[build-system]`을 두지 않는다 (uv가 가상 프로젝트로 취급, 패키지 빌드/설치 없음).

```bash
# 의존성 설치 (서비스 폴더에서)
cd seoul_restaurant_recsys_auth && uv sync
# 실행 (app/main.py 작성 후)
uv run fastapi dev app/main.py

# 정리
rm -rf <프로젝트 폴더> && uv cache clean && uv python uninstall --all && brew uninstall uv
```

주의점:

- recommend의 점수 계산은 CPU 작업. `async def` 안에서 돌리면 이벤트 루프가 막히므로 `def` 엔드포인트(스레드풀)로 두거나 워커 프로세스 수로 대응
- Redis Streams 소비는 API 프로세스와 분리된 worker 프로세스에서 실행 (같은 이미지, 다른 실행 명령)
- JWT는 RS256. auth가 개인키로 서명, Kong이 공개키로 검증

### 3.2 폴리글랏 공통 규약

언어가 달라도 서비스 간 계약은 하나로 맞춤.

| 항목 | 규약 |
|---|---|
| API 명세 | 서비스별 OpenAPI 문서 (FastAPI 자동 생성, Spring은 springdoc) |
| 이벤트 | Redis Streams 메시지는 JSON, 스키마 파일을 `contracts/`에 두고 양쪽이 참조 |
| 유저 식별 | `X-User-Id` 헤더 |
| 요청 추적 | `X-Request-Id` 헤더를 모든 서비스가 로그에 포함하고 다음 호출로 전달 |
| 응답 형식 | 공통 래퍼 `{code, result}` (`code`는 HTTP 상태코드), 오류는 `result`에 `{errorCode, message}`. 상세는 `spec/convention/api.md` |
| 상태 확인 | `/health/live`, `/health/ready` |
| 로그 | JSON 한 줄 형식 |

리포 구조 (모노리포, 루트 폴더명 `seoul_restaurant_recsys`):

```
seoul_restaurant_recsys/
├── spec/
│   ├── plan/                          # 기획서
│   └── convention/                    # 코딩/Git/API 규약
├── contracts/                         # OpenAPI, 이벤트 스키마
├── gateway/                           # Kong 선언형 설정
├── infra/
│   ├── postgres/init.sql              # 서비스별 DB 생성(auth, place, rc), PostGIS 확장
│   ├── e2e/                           # 서비스 횡단 종단 스크립트 (6일차)
│   └── observability/                 # Alloy, Loki, Prometheus, Grafana (7일차, `obs` profile)
├── web/                               # 지도 페이지 (8일차, Kong `/map` 뒤 nginx, 네이버 지도 JS API v3)
├── front/                             # iOS 앱 (SwiftUI, XcodeGen `project.yml`, `Packages/TastileCore` 순수 로직, 테스트는 로컬 `scripts/test.sh`)
├── seoul_restaurant_recsys_auth/      # auth: FastAPI (app/)
├── seoul_restaurant_recsys_place/     # place: Kotlin + Spring Boot (Gradle)
├── seoul_restaurant_recsys_rc/        # recommend: FastAPI (app/, api·worker·batch)
├── data/                              # 음식점 적재, 합성 데이터 생성기
├── loadtest/                          # k6 (7일차, `loadtest` profile, 결과 요약 `results/`)
├── docker-compose.yml             # PostgreSQL(PostGIS), Redis, (profile) app·loadtest·obs 서비스
├── .env.dev                           # 로컬 개발용 환경변수 (git 제외)
└── README.md
```

서비스 이름과 폴더 이름 대응: auth = `seoul_restaurant_recsys_auth`, place = `seoul_restaurant_recsys_place`, recommend = `seoul_restaurant_recsys_rc`. 문서와 대화에서는 짧은 서비스명(auth, place, recommend)을 쓴다.

브랜치 전략은 Git Flow (`main` / `develop` / `feature/*` / `release/*` / `hotfix/*`). 세부 규칙은 `spec/convention/git.md`를 따른다.

## 4. 데이터

### 음식점 (실데이터)

- **확정**: 소상공인 상가(상권)정보 CSV(공공데이터포털)의 서울 음식점 업종. 경도/위도(WGS84)가 포함되어 좌표 변환이 필요 없음
- 배경 지도는 네이버 지도 JS API v3 (8일차 변경, 원안 VWorld 타일). 음식점 데이터 소스로는 쓰지 않음
- 적재: raw 적재 → SQL로 `restaurant`에 변환(upsert). 테이블 설계는 [db-design.md](db-design.md) 참고
- 대안: 서울시 음식점 인허가 데이터 (폐업 필터링, TM 좌표 변환 필요)
- 저장: `geometry(Point, 4326)` + GiST 인덱스, 거리 계산은 미터 단위 좌표계로 변환

### 유저/리뷰 (합성 데이터)

랜덤 생성 금지. 페르소나 기반으로 생성해야 평가가 의미를 가짐.

- 유저별 숨은 취향: 업종 선호도 벡터, 가격대, 활동 거점(집/직장 좌표), 거리 민감도
- 방문 확률: 취향 일치도가 높을수록, 거점에서 가까울수록 높게 + 노이즈
- 평점: 취향 일치도 기반 + 노이즈
- 시간 패턴: 직장 근처 점심, 집 근처 저녁
- 규모: 1만 유저로 시작, 부하 테스트 때 100만까지 확대

포트폴리오에는 합성 데이터임을 명시하고 "시뮬레이션 기반 검증"으로 표기.

## 5. 추천 로직

2단계 구조.

1. **후보 검색 (place)**: 화면 bbox로 공간 인덱스 조회
   `WHERE geom && ST_MakeEnvelope(minx, miny, maxx, maxy, 4326)`
2. **재정렬 (recommend)**: 유저 벡터와 후보 음식점 벡터의 내적으로 점수 계산 후 상위 N개 반환

- 학습: 협업 필터링(ALS, 파이썬 `implicit` 라이브러리)으로 유저/음식점 벡터 생성
- 벡터 저장: Redis. 후보가 수백 개 수준이라 별도 벡터 DB 없이 메모리 내 계산
- 콜드 스타트: 기록이 N건 미만이면 해당 영역 인기순
- 폴백: recommend 타임아웃/장애 시 place가 인기순으로 응답 (서킷 브레이커)

## 6. 화면 기준 추천의 설계 포인트

면접에서 설명할 핵심 3가지.

| 문제 | 대응 |
|---|---|
| 줌아웃 시 후보가 수만 개 | 줌 레벨별로 격자 단위 상위 후보만 미리 집계해서 사용 |
| 지도 이동마다 bbox가 달라 캐시 불일치 | bbox를 격자(타일) 단위로 맞춰서 후보를 캐싱 |
| 개인화 결과는 통째로 캐싱 불가 | 후보는 공용 캐시, 정렬만 유저별로 수행 |

## 7. 평가

- 분할: 유저별 이벤트를 시간순으로 정렬, 마지막 20%를 테스트로 분리
- 지표: precision@10, recall@10, NDCG@10
- 비교 기준: 인기순, 거리순
- 추가 검증: 모델이 복원한 취향과 생성 시 심어둔 숨은 취향의 일치도
- (여유) 실제 공개 리뷰 데이터셋으로 같은 알고리즘을 노트북에서 1회 검증

## 8. API 초안

공개 API는 `/api/v1` 접두사, 내부 API는 `/internal/v1`, 헬스체크는 버전 없이 `/health/*`. 줌은 프론트(지도 라이브러리)가 다루고, 서버는 bbox로 시작해 6일차에 타일 경로(`/tiles/{z}/{x}/{y}`)를 추가한다.

| 메서드 | 경로 | 서비스 | 설명 |
|---|---|---|---|
| POST | /api/v1/auth/signup | auth | 회원가입 |
| POST | /api/v1/auth/login | auth | 로그인, 토큰 발급 |
| POST | /api/v1/auth/refresh | auth | 토큰 갱신 |
| GET | /api/v1/places?bbox=...&category=&limit= | place | 화면 내 음식점 (비로그인: 인기순) |
| GET | /api/v1/places/tiles/{z}/{x}/{y} | place | 줌/타일 기반 조회, 타일 캐시 (6일차 추가) |
| GET | /api/v1/places/recommend?bbox=... | place | 화면 내 개인화 추천 |
| GET | /api/v1/places/{id} | place | 음식점 상세 |
| POST | /api/v1/places/{id}/reviews | place | 리뷰 등록 → 이벤트 발행 |
| POST | /internal/v1/rank | recommend | 후보 ID 목록 + 유저 ID → 정렬 결과 (내부용) |

## 9. 1주일 일정

| 일차 | 작업 | 완료 기준 |
|---|---|---|
| ✅ ~~0 (init)~~ | ~~리포 구조, 기획서/규약/README 작성, 서비스 스캐폴딩(auth, place, rc), docker-compose 뼈대, `main`/`develop` 브랜치와 첫 커밋~~ | ~~`uv sync`, Gradle 빌드, `docker compose up` 통과~~ |
| ✅ ~~1~~ | ~~docker-compose 기동(PostgreSQL+PostGIS, Redis), 음식점 데이터 적재, bbox 조회 API (Kotlin), **auth(FastAPI): 가입/로그인/토큰 갱신**~~ | ~~bbox로 음식점이 조회됨, 가입 후 로그인해 토큰 발급~~ |
| ✅ ~~2~~ | ~~합성 유저/이벤트 생성기(파이썬), 적재~~ | ~~1만 유저의 방문/리뷰 데이터 생성~~ |
| ✅ ~~3~~ | ~~ALS 학습 배치, 벡터 저장, 평가 스크립트~~ | ~~인기순/거리순 대비 지표 수치 확보~~ |
| ✅ ~~4~~ | ~~recommend API(FastAPI), place 연동, 콜드 스타트, 폴백~~ | ~~화면 기준 개인화 추천 동작~~ |
| ✅ ~~5~~ | ~~gateway(Kong, auth의 JWT 검증 연동)~~ | ~~로그인 후 토큰으로 추천 호출~~ |
| ✅ ~~6~~ | ~~Kafka 이벤트 → recommend-worker에서 유저 벡터 갱신, 타일 캐시~~ | ~~리뷰 등록 후 추천 결과가 바뀜~~ |
| ✅ ~~7~~ | ~~부하 테스트(k6), 관측(Grafana 대시보드 하나에 Loki 로그 수집 + Prometheus 지표), README와 수치 정리~~ (지도 페이지 `web-map-page`와 선택 T6는 8일차로 이월, 2026-12-08) | ~~처리량/응답시간 수치 확보, `requestId`로 서비스 간 로그 검색, k6 부하 중 p95/처리량/에러율/캐시 적중률을 대시보드에서 확인~~ |

### 우선순위

- **절대 빼지 않는 것**: 공간 검색, 추천, 평가 수치 (1~4일차)
- **Kafka 도입 (2026-11-16 결정)**: KRaft 단일 노드, 토픽 `place.review-created`. 발행 실패는 유실 허용(아웃박스·DLQ 비범위). 근거는 [infra-kafka-events](../features/infra-kafka-events.md)
- **Redis Streams로 전환 (2026-12-09 결정)**: 배포 메모리 예산(Lightsail 2GB)에서 Kafka(약 350MiB)가 과해 이미 쓰는 Redis의 스트림으로 바꾼다. port 뒤라 어댑터만 교체. 근거는 [infra-redis-streams-events](../features/infra-redis-streams-events.md)
- **밀리면 빼는 순서**: 쿠버네티스 배포 → Kafka → gateway
- **관측 범위 (2026-11-15 결정)**: 7일차에 로그(Loki)와 지표(Prometheus)를 Grafana로 묶는다. 분산 추적(OpenTelemetry/Tempo)은 `X-Request-Id` 로그 검색으로 대신하고 1주일 이후로 미룬다
- **1주일 이후로 미루는 것**: 쿠버네티스 배포, 분산 추적, 줌 레벨 전략 고도화, 실데이터셋 검증, 100만 유저 부하 테스트

코틀린은 place 한 곳에만 사용. 1일차에 코틀린에서 크게 막히면 place를 자바로 전환하고 진행 (구조는 동일).

## 10. 포트폴리오에 담을 것

### 확보할 수치

- 추천 정확도: 인기순/거리순 대비 precision@10, NDCG@10
- 공간 검색: 음식점 건수, bbox 조회 응답 시간 (인덱스 전/후)
- 추천 API: p95 응답 시간, 초당 처리량
- 캐시: 타일 캐시 적용 전/후 응답 시간, 적중률
- 데이터 규모: 유저 수, 이벤트 수

### 예상 질문

- 왜 MSA로 나눴나? 추천을 분리한 기준은?
- 서비스마다 언어가 다른 이유는? 폴리글랏의 운영 비용은 어떻게 줄였나?
- FastAPI에서 CPU 연산(점수 계산)은 어떻게 처리했나?
- 합성 데이터로 낸 평가 수치는 어떤 의미가 있나?
- 줌아웃해서 서울 전체가 보이면 어떻게 처리하나?
- 개인화 결과는 어떻게 캐싱했나?
- recommend 서비스가 죽으면 어떻게 되나?
- 신규 유저에게는 무엇을 추천하나?
- 유저 벡터는 언제, 어떻게 갱신되나?

## 11. 주의

- 기술을 넣는 것 자체가 목표가 되지 않게. 각 기술은 "필요해서 썼다"는 이유가 있어야 함 (언어 선택도 마찬가지)
- 1주일 범위는 빡빡함. 4일차까지의 핵심이 동작하는 것을 최우선으로
- 평가 수치 없이 "만들었다"로 끝나면 앞의 두 프로젝트와 차별점이 사라짐