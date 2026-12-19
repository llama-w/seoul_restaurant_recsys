# Tastile — 서울 음식점 개인화 추천

지도 화면(bbox) 안의 서울 음식점을 유저 취향 순으로 추천하는 폴리글랏 MSA. 백엔드 3개 서비스 + iOS 앱 + 웹 지도 페이지.
취향(taste) 기반 추천과 지도 타일(tile) 단위 캐싱에서 이름을 땄습니다. 1주일 MVP로 시작해 포트폴리오로 정리하고 있습니다.

> **상태**
> - 백엔드: auth·place·recommend·gateway(Kong)·Redis Streams 이벤트·관측(Grafana)·부하 테스트(k6)까지 docker compose로 돌아갑니다. 수치는 [수치](#수치) 절
> - **iOS 앱**: 지도 홈, 검색, 로그인(이메일·카카오), 온보딩, 식당 상세, 리뷰 쓰기, 내 기록(먹 등급·칭호·즐겨찾기·내 리뷰)까지 완성. 웹 지도 페이지(네이버 지도 JS) 완성. 화면은 [화면](#화면) 절
> - 다음: 즐겨찾기 폴더·공유 → 공개 맛집 리스트·좋아요 → AWS 배포(Terraform) → 2027년 1월 App Store

## 서비스
| 서비스 | 폴더 | 스택 | 역할 |
|---|---|---|---|
| auth | `seoul_restaurant_recsys_auth` | Python, FastAPI | 가입, 로그인, JWT 발급 |
| place | `seoul_restaurant_recsys_place` | Kotlin, Spring Boot 4.1, PostGIS | 음식점 조회, 화면 기준 공간 검색, 리뷰 |
| recommend | `seoul_restaurant_recsys_rc` | Python, FastAPI, implicit(ALS), Redis | 후보 재정렬, 벡터 학습/갱신 |
| recommend-worker | `seoul_restaurant_recsys_rc` | Python, Redis Streams | 리뷰 이벤트 소비, 유저 벡터 즉시 갱신(fold-in) |
| gateway | `gateway/` | Kong | 라우팅, JWT 검증 |
| **iOS 앱** | `front/` | Swift, SwiftUI, 네이버 지도 iOS SDK, XcodeGen | 지도 홈, 검색, 로그인, 식당 상세, 리뷰, 내 기록(먹 등급·칭호) |
| **웹 지도** | `web/` | 정적 HTML/JS, 네이버 지도 JS v3, nginx | 지도 위 추천·타일 시연 (`/map`) |

추천은 place가 bbox로 후보를 검색하고(PostGIS), 화면 안 가게마다 `0.6 × 취향 + 0.25 × 가까움(화면 가운데) + 0.15 × 평판`으로 점수를 매깁니다. 취향은 온보딩 최애와 내 리뷰 별점에서 나와 이용자가 한 명이어도 동작합니다. 취향이 없으면 평판 → 가까운 순입니다 ([place-taste-recommend](spec/features/place-taste-recommend.md)).
가짜 이용자 기록으로 학습한 ALS(recommend의 유저 벡터 내적)는 지우지 않고 `PLACE_RECOMMEND_ENGINE=als`로 다시 켤 수 있습니다(기본 `taste`는 recommend를 부르지 않음). 실제 회원 100명이 각각 5곳 이상 기록을 남기면 다시 검토합니다.

## 화면

### iOS 앱 (`front/`, SwiftUI)
네이버 지도 위에 화면 안 추천을 핀과 하단 목록으로 보여 줍니다. 리뷰를 쓰면 취향이 바뀌고, 리뷰 수에 따라 "먹 등급"이 오릅니다. 실행: [front/README.md](front/README.md)

<p>
  <img src="docs/img/ios-records-hero.png" width="260" alt="내 기록: 먹고수 Lv.3, 칭호 가성비 헌터·카페 러버, 리뷰 쓰기·내 리뷰 버튼, 즐겨찾기 목록">
  <img src="docs/img/ios-map-focus.png" width="260" alt="즐겨찾기를 눌러 지도가 성수 초밥으로 이동하고 핀과 목록이 선택된 화면">
  <img src="docs/img/ios-title-earned.png" width="260" alt="리뷰를 남긴 뒤 '고독한 미식가 칭호를 얻었어요!' 알림">
</p>

*왼쪽: 내 기록 (먹 등급 + 칭호). 가운데: 즐겨찾기를 누르면 지도에서 그 가게로 이동. 오른쪽: 리뷰 뒤 새 칭호 알림. UI 테스트용 가짜 서버 데이터로 찍었습니다*

| 화면 | 하는 일 | 스펙 |
|---|---|---|
| 지도 홈 | 화면 안 추천 핀·목록, 업종 칩, `취향`/`인기` 전환, 주소·역·가게 검색. 지도를 움직이면 0.3초 뒤 다시 추천 | [front-map-home-redesign](spec/features/front-map-home-redesign.md) |
| 로그인·온보딩 | 이메일·카카오 로그인, 최애 음식 고르기 | [front-ios-mvp](spec/features/front-ios-mvp.md) |
| 식당 상세·리뷰 | 평점·태그 요약, 별점·표정·태그(혼밥, 여럿이, 가성비, 웨이팅, 청결) 리뷰 | [front-restyle-screens](spec/features/front-restyle-screens.md) |
| 내 기록 | 먹 등급, 칭호, 즐겨찾기(누르면 지도 이동), 내 리뷰 목록. 프로필 동그라미로 내 정보 | [front-my-records](spec/features/front-my-records.md), [front-meok-levels-hero](spec/features/front-meok-levels-hero.md) |

**먹 등급** (리뷰 수): 🍼 먹린이(0) → 🍙 먹새내기(1) → 🔥 먹고수(3) → 😋 맛잘알(10) → 👑 먹신(30). 기기 언어가 한국어가 아니면 Food Baby → Food God.
**칭호** (리뷰 5개 이상, 절반 넘게 해당): 🍜 고독한 미식가, 👨‍👩‍👧 회식 대장, 💰 가성비 헌터, ⏳ 웨이팅 장인, 업종 러버. 최대 2개를 보여 주고, 새로 얻으면 알림이 뜹니다.

- 구조: 순수 로직(좌표·bbox, 응답 디코딩, 오류 분류, 상태 모델, 먹 등급·칭호 계산)은 UI·SDK를 import하지 않는 로컬 패키지 `TastileCore`로 분리해 시뮬레이터 없이 `swift test`로 검증합니다(266개). 앱 쪽은 지도 어댑터와 화면만 가집니다. 백엔드와 같은 헥사고날 원칙입니다
- 토큰은 키체인에 저장하고, 요청마다 `X-Request-Id`를 남겨 백엔드 로그(Grafana)와 이어 봅니다. 401이면 인기순으로 폴백합니다
- 지도 키는 gitignore된 `Secrets.xcconfig`로만 넣고, Client Secret은 앱에 넣지 않습니다
- 가짜 리뷰·가짜 이용자는 넣지 않습니다. 가게는 공공데이터(소상공인 상가정보)만 씁니다
- 디자인 첫 시안: [docs/design/stitch](docs/design/stitch) (Google Stitch). 지금 화면은 따뜻한 주황·민트 톤으로 다시 만들었습니다

### 웹 지도 페이지 (`http://localhost:9000/map/`)
지도를 움직이면 화면(bbox) 안 추천 20개가 마커와 목록으로 바뀝니다. 상태 줄에 응답의 `strategy`(`popularity`/`preference`/`als`)를 그대로 보여 줍니다. 스펙: [web-map-page](spec/features/web-map-page.md)

아래 두 화면은 ALS가 기본이던 때(2026-12-11 이전) 찍었습니다. 지금 기본(engine=taste)에서는 합성 유저 토큰도 `popularity`이고, `PLACE_RECOMMEND_ENGINE=als`로 띄우면 같은 화면이 나옵니다.

![비로그인: 서울시청 줌 15, 인기순 추천 20개](docs/img/map-popularity.png)
*비로그인 (`popularity`). 상태 줄의 `X-Request-Id`를 대시보드 `요청 id`에 넣으면 이 요청의 gateway·place·recommend 로그가 나온다*

![합성 유저 1000000 토큰: 같은 화면, ALS 개인화 추천](docs/img/map-als.png)
*합성 유저 1000000의 개발 토큰 (`als`): 같은 화면에서 추천 목록이 바뀐다*

![줌 16: 지도 영역 1060×816을 덮는 타일 20개, X-Cache 전부 HIT](docs/img/map-tiles-z16.png)
*줌 16 타일 (주황 점 = 타일 API의 영역 안 음식점, 번호 마커 = 추천): 화면을 덮는 타일 20개를 불러 그린다. 한 번 불린 타일이라 모두 `HIT`*

## 아키텍처

> 이벤트 전달은 6일차에 Kafka로 시작했고, 2026-12에 메모리 예산 때문에 Redis Streams로 바꿨습니다.

```mermaid
flowchart LR
  IOS[iOS 앱<br/>SwiftUI + 네이버 지도 SDK] --> GW[gateway: Kong]
  C[웹 지도 페이지<br/>네이버 지도 JS v3] --> GW
  GW -->|/map| WEB[web<br/>nginx 정적]
  GW --> AUTH[auth<br/>FastAPI]
  GW --> PLACE[place<br/>Kotlin / Spring]
  PLACE -->|후보 재정렬 요청| REC[recommend-api<br/>FastAPI]
  PLACE -.->|리뷰 이벤트| EV{{Redis Streams<br/>place.review-created}}
  EV -.-> W[recommend-worker]
  AUTH --> DB1[(DB: auth)]
  PLACE --> DB2[(DB: place<br/>PostGIS)]
  W --> DB3[(DB: rc)]
  W --> R[(Redis<br/>벡터 / 타일 캐시)]
  REC --> R
  B[학습 배치 ALS] --> R
  DB3 --> B
```

- Postgres 인스턴스 하나에 서비스별 데이터베이스(`auth`, `place`, `rc`)를 분리하고, 다른 서비스 DB는 직접 조회하지 않습니다.
- JWT는 게이트웨이에서 검증하고, 내부 서비스는 `X-User-Id` 헤더로 유저를 식별합니다.
- 각 서비스는 헥사고날 구조로 도메인을 프레임워크와 분리합니다.

```mermaid
flowchart LR
  subgraph IN[adapter / in]
    WEB[REST 컨트롤러]
    MSG[이벤트 소비자]
  end
  subgraph APP[application]
    PIN[port in<br/>유스케이스]
    SVC[service]
    POUT[port out]
  end
  subgraph DOM[domain]
    D[엔티티 / 값 객체 / 규칙]
  end
  subgraph OUT[adapter / out]
    DB[(영속성<br/>JPA, SQLAlchemy)]
    CLI[HTTP 클라이언트<br/>서킷 브레이커]
    CACHE[(Redis)]
  end
  WEB --> PIN
  MSG --> PIN
  PIN --> SVC
  SVC --> D
  SVC --> POUT
  POUT -.구현.-> DB
  POUT -.구현.-> CLI
  POUT -.구현.-> CACHE
```

## 개발 방식

스펙 주도(SDD) + 테스트 주도(TDD)로 진행하고, AI(Claude Code)는 이 규칙 안에서 구현을 돕는 페어로 씁니다. "프롬프트로 한 번에 생성"이 아니라, **사람이 스펙과 설계를 결정하고 AI가 규칙에 맞춰 구현하는 방식**입니다.

```mermaid
flowchart LR
  S[1. 스펙 작성<br/>spec/features] --> R[2. 설계 리뷰/승인<br/>사람이 결정]
  R --> T[3. 인수 조건을 테스트로<br/>실패 확인 - TDD]
  T --> I[4. 구현<br/>AI + 사람 리뷰]
  I --> PR[5. PR + CI<br/>테스트, 린트]
  PR --> M[6. develop 병합]
  M -.스펙과 대조.-> S
```

| 영역 | 내용 |
|---|---|
| 스펙이 기준 | [기획서](spec/plan/seoul-restaurant-recsys-plan.md), [DB 설계](spec/plan/db-design.md), [규약](spec/convention/README.md), 기능 스펙(`spec/features/`)을 먼저 쓰고 구현. 스펙과 다르게 구현하려면 스펙을 먼저 고침 |
| AI 작업 규칙 | [CLAUDE.md](CLAUDE.md)에 원칙(SDD, TDD, 헥사고날, Git Flow, 비밀값 금지, 요청받지 않은 기능 금지)을 명시해 AI가 매 세션 같은 규칙으로 일함 |
| 사람의 역할 | 데이터 소스, DB 분리 수준, 마이그레이션 도구, API 문서화 방식 같은 **설계 결정**은 대안과 트레이드오프를 비교해 직접 승인. 결정 이유는 문서의 "결정 사항"에 기록 |
| 품질 게이트 | PR마다 GitHub Actions가 테스트와 린트 실행 (`ci-place`, `ci-python`). Testcontainers로 실제 PostGIS에서 테스트 |
| 협업 규약 | Git Flow(`main`/`develop`/`feature/*`), Conventional Commits, 모든 변경은 PR로 병합 |
| 계약 우선 | 서비스 간 API는 OpenAPI yml(`contracts/`)을 기준으로 양쪽을 맞춤 |
| AI 에이전트 팀 | 팀장(사람과의 창구, 판정·병합) → 기획자(스펙 초안) → 개발자(Claude, TDD 구현) ⇄ QA(Codex, 인수 조건 재실행·변이 확인). **구현과 검증을 다른 회사 모델로 나눠** 같은 사각지대를 줄이고, 스펙·설계 승인은 사람이 함. 운영 기록: [team/](team/README.md) |

### 이 저장소에서 실제로 한 결정 예시
- DB를 스키마가 아니라 **서비스별 데이터베이스로 분리**: 스키마 분리는 조인이 기술적으로 가능해서 규칙으로만 막히기 때문
- 통계를 `restaurant`에 넣지 않고 **`restaurant_stat`으로 분리**: 갱신이 잦은 값을 기준 데이터와 분리하고, 재집계로 복구 가능하게 하려고
- **Spring REST Docs 대신 OpenAPI yml 통일**: 폴리글랏 환경에서 문서 체계를 하나로 맞추기 위해
- 이벤트 전달은 **6일차에 Kafka로 시작 → 2026-12 메모리 예산(배포 목표 2GB VM) 때문에 Redis Streams로 전환**: API와 이벤트 소비(worker)를 분리하고 worker가 죽어도 이벤트가 남는 구조는 그대로. 발행(`ReviewEventPublisher`)·소비(`ApplyReviewEventUseCase`)를 port 뒤에 둔 덕에 어댑터만 바꿨고, 개발 스택 메모리가 약 380MiB 줄었다 ([근거](spec/features/infra-redis-streams-events.md))

## 문서
- [기획서](spec/plan/seoul-restaurant-recsys-plan.md)
- [규약](spec/convention/README.md): Git, API, 아키텍처, 코드 스타일
- [기능 스펙](spec/features/README.md)

## 수치
기획서 §10 "확보할 수치". 근거 명령은 [loadtest/README.md](loadtest/README.md), 스펙은 [docs-portfolio-metrics](spec/features/docs-portfolio-metrics.md).

> **합성 데이터, 개발 PC 1대 기준** (Apple M5 Pro, Docker VM 15 CPU·11.7GiB, 같은 VM에서 k6 실행). 측정 간 편차가 있어(같은 조건에서 날짜에 따라 처리량 20~50% 차이) 부하 값은 2026-12-03 한 세션에서 연속 측정한 값만 씁니다.

| 항목 | 값 | 조건 | 출처 |
|---|---|---|---|
| 데이터 규모 | 음식점 11,371건(활성, **합성**. 실데이터 0건), 합성 유저 10,000명(이벤트가 있는 유저 전체 10,026명), 이벤트 544,177건 | 2026-12-03 | [results/data-size-1203.md](loadtest/results/data-size-1203.md) |
| 추천 정확도 | precision@10 / recall@10 / NDCG@10 — ALS 0.0133 / 0.1042 / 0.0513, 인기순 0.0043 / 0.0332 / 0.0159, 거리순 0.0122 / 0.1056 / 0.0505 | 화면(screen) 평균, 시간순 80/20 분할, `model_run` id 2 (3일차 평가, 재평가 없음) | [results/model-run-2-report.md](loadtest/results/model-run-2-report.md) |
| 공간 검색 | 인덱스 사용 / 미사용 중앙값: 줌 15 0.110 / 0.944ms, 줌 13 0.624 / 1.164ms, 서울 전체 2.361 / 2.335ms (서울 전체는 플래너가 인덱스 대신 Seq Scan을 고름) | `EXPLAIN (ANALYZE, BUFFERS)` 5회 중앙값, place SQL과 같은 쿼리 `limit 50`, 미사용은 세션 설정으로만 끔 | `sh loadtest/bbox_index.sh`, [results/bbox-index-1203.md](loadtest/results/bbox-index-1203.md) |
| 추천 API | **VU 50: 544.6 req/s, p95 135.50ms, 에러율 0%** (VU 10: 491.42 req/s, p95 30.72ms / VU 30: 494.18 req/s, p95 97.97ms, 모두 에러 0%) | gateway 경유, Kong 워커 2, 측정 2분, `model_run` 6(서빙), 가상 스레드 끔, 커밋 `f052baf` | [VU 10](loadtest/results/recommend-1203-2156.json), [VU 30](loadtest/results/recommend-1203-2159.json), [VU 50](loadtest/results/recommend-1203-2201.json) |
| 타일 캐시 | bbox API p50/p95 3.03/8.69ms 대 타일 API 3.20/8.76ms, 적중률 0.99989, HIT p95 8.76ms 대 MISS p95 10.69ms | 80/20 hot 분포, VU 30, 각 2분, 커밋 `f052baf` | [results/tiles-1203-2204.json](loadtest/results/tiles-1203-2204.json) |

- 추천 API 대표 행은 에러율 1% 미만인 가장 높은 VU(50)입니다. VU를 10에서 50으로 올려도 처리량이 약 490~545 req/s에 머물고 p95만 늘어납니다. 이때 recommend 컨테이너 CPU가 VU와 상관없이 약 1.2코어(119~127%)에서 멈춰, uvicorn 프로세스 1개인 recommend가 병목으로 보입니다(place 58~67%, postgres 18~20%) — [results/cpu-1203.md](loadtest/results/cpu-1203.md)
- 타일 캐시는 이 규모(음식점 1.1만 건)에서 bbox API보다 빠르지 않습니다. 인덱스를 탄 bbox 쿼리가 1ms 미만이라 DB가 병목이 아니고, 두 API 모두 gateway(CPU 약 1.6코어)·place·k6가 같은 VM을 나눠 쓰는 쪽에서 막힙니다. 캐시 HIT과 MISS의 p95 차이(8.76 대 10.69ms)가 캐시 자체의 효과입니다

![k6 부하 중 Grafana 대시보드 (recommend-1203-2201, VU 50)](docs/img/dashboard-k6-recommend-vu50.png)
*k6 부하 중 대시보드: `recommend-1203-2201`(VU 50) 구간의 처리량·p95·에러율·VU와 같은 기간의 로그 집계*

![requestId로 gateway·place·recommend 로그 추적](docs/img/request-trace.png)
*요청 추적: gateway 경유 추천 요청 하나의 `X-Request-Id`를 대시보드 `요청 id`에 넣으면 gateway → place → recommend(`/internal/v1/rank`) 로그가 함께 나온다*

### place 가상 스레드 끔/켬
같은 세션(2026-12-03 21:29~21:39, `model_run` 5)에서 끔·켬을 이어서 측정했습니다.

| VU | 끔 req/s · p95 | 켬 req/s · p95 | 출처 |
|---|---|---|---|
| 30 | 721.93 · 63.88ms | 745.83 · 63.56ms | [끔](loadtest/results/recommend-vt-off-1203-2129.json), [켬](loadtest/results/recommend-vt-on-1203-2134.json) |
| 50 | 652.51 · 111.77ms | 580.49 · 125.59ms | [끔](loadtest/results/recommend-vt-off-1203-2131.json), [켬](loadtest/results/recommend-vt-on-1203-2137.json) |

차이는 VU 30에서 +3%, VU 50에서 -11%로 방향이 일정하지 않아 측정 간 편차 수준으로 봅니다. 두 경우 모두 recommend CPU가 약 1.2코어(119~132%)에서 포화되고 place는 56~68%라, place의 요청 스레드 모델을 바꿔도 처리량이 늘지 않습니다([results/cpu-1203.md](loadtest/results/cpu-1203.md)). 기본값은 끔(`PLACE_VIRTUAL_THREADS=false`)으로 둡니다. 이 세션 값은 위 대표 수치(21:56~)와 다른 세션이라 서로 비교하지 않습니다.

## 로컬 실행
필요: Docker, [uv](https://docs.astral.sh/uv/), JDK 25

```bash
cp .env.example .env.dev
docker compose --env-file .env.dev up -d   # PostgreSQL(PostGIS), Redis

cd seoul_restaurant_recsys_auth && uv sync && uv run pytest          # auth
cd seoul_restaurant_recsys_rc && uv sync && uv run pytest            # recommend
cd seoul_restaurant_recsys_place && ./gradlew build                  # place (Docker 필요)
```

### 처음부터 추천 호출까지 (docker compose)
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

### gateway 경유 호출 (클라이언트 진입점, 포트 9000)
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

### 리뷰 등록 → 추천 변화 (6일차, Redis Streams)
`--profile app`이면 recommend-worker도 함께 뜹니다. place가 리뷰를 커밋한 뒤 Redis 스트림 `place.review-created`에 이벤트를 넣고(`XADD`, 필드 `payload` = 계약 JSON), recommend-worker가 소비자 그룹 `recommend-worker`로 읽어 `rc.interaction`에 저장한 다음 그 유저의 벡터를 아이템 벡터는 고정한 채 다시 계산(fold-in)해 서빙 중인 모델의 Redis에 씁니다. 기본 engine=taste에서는 추천이 place의 리뷰를 바로 읽으므로, 신규 유저는 첫 5점 리뷰로 `popularity`에서 `preference`로 바뀝니다(engine=als면 worker 반영 뒤 `als`).

```bash
# 위 1·2(음식점 적재)를 마친 뒤. 가입 → 리뷰 3건 → preference 전환·순서 변화 → 409·401 → interaction 3행 → worker 재시작 후에도 3행
#   → worker 정지 중 리뷰는 스트림에 남았다가 재기동 후 반영(10) → 미확인 0(11). 끝나면 만든 계정·리뷰를 지우고 통계를 다시 계산
sh infra/e2e/review_changes_recommend.sh
docker compose --env-file .env.dev logs -f recommend-worker    # 기동 로그(stream·group·consumer), 이벤트별 처리 로그

# 스트림 길이(최근 약 1만 건만 보관, MAXLEN ~ 10000)와 소비자 그룹의 미확인(PEL) 수
docker compose --env-file .env.dev exec redis redis-cli XLEN place.review-created
docker compose --env-file .env.dev exec redis redis-cli XPENDING place.review-created recommend-worker
docker compose --env-file .env.dev exec redis redis-cli XINFO GROUPS place.review-created
```

- 스트림은 첫 `XADD`가 만들고, 그룹은 worker가 기동 시 `XGROUP CREATE … 0 MKSTREAM`으로 만듭니다(worker보다 먼저 쌓인 이벤트도 처리). worker는 고정 소비자 이름 `worker-1`(`RC_WORKER_CONSUMER`)로 자기 미확인분을 먼저 처리하고, 60초마다 `XAUTOCLAIM`으로 다른 이름에 남은 미확인분을 가져옵니다. 처리 후 `XACK`(최소 한 번 + `eventId` 멱등)
- Kafka에서 옮겨 온 개발 PC라면 남은 볼륨을 지워도 됩니다: `docker volume rm seoul_restaurant_recsys_kafkadata` (`--profile kafka`와 호스트 포트 9094는 없어졌습니다)
- 메모리(`docker stats --no-stream`, app+obs profile 같은 기동 상태): 전환 전 합계 1,674.8MiB(kafka 410.7MiB 포함) → 전환 후 1,291.6MiB(**-383.2MiB**). redis는 14.3 → 15.2MiB(+0.9MiB). 컨테이너별 값은 측정 시점마다 흔들립니다
- 한계(발행 유실): 발행은 리뷰 커밋 후 동기 `XADD`(Redis 명령 타임아웃 200ms)이고, Redis 장애 중 실패한 이벤트는 WARN 로그만 남기고 잃습니다(리뷰는 201로 저장됨). 스트림이 1만 건을 넘게 쌓이면 가장 오래된 미처리 엔트리가 잘립니다(`reason=trimmed` 로그). 아웃박스·DLQ는 범위 밖이고, 그 리뷰는 `rc.interaction`에 들어가지 않으므로 다음 학습으로도 복구되지 않습니다
- 한계(학습 전환 경합): 학습이 `interaction`을 읽은 뒤부터 `rc:model:current`가 바뀌기 전까지 들어온 이벤트는 이전 run에만 반영되고 새 run의 벡터에서는 빠집니다(그 유저의 다음 이벤트나 다음 학습에서 복구)

- 포트(호스트): gateway 9000(외부 진입점). auth 8000, recommend 8001(내부 API 직접 확인용), place 8080, postgres 5432, redis 6379는 `127.0.0.1`에만 열려 있어 같은 PC에서의 직접 디버깅만 가능합니다(다른 PC에서 DB 클라이언트로 붙을 수 없음. 같은 PC의 `data/` 도구·`uv run pytest`·DB 클라이언트는 `localhost`로 그대로 동작)
- Redis 영속: 이름 있는 볼륨 `redisdata` + AOF(`appendfsync everysec`)라 `down`/`up`, 컨테이너 재생성, 재부팅 뒤에도 학습 모델(`rc:model:*`)과 fold-in 벡터가 남습니다(잃는 범위 최대 약 1초). 리뷰 이벤트 스트림(`place.review-created`)과 소비자 그룹·미확인분도 같은 이유로 남습니다. 모델 초기화가 필요하면 `docker compose down -v`(모든 볼륨 삭제) 또는 재학습(4)
- 로그 로테이션: 모든 서비스가 `json-file` 드라이버에 `max-size 10m`, `max-file 3`(컨테이너당 최대 약 30MB). `docker compose logs`와 Alloy 수집은 그대로입니다
- compose 정적 검사: `sh infra/compose_check.sh` (Docker 데몬 불필요, compose CLI와 jq만. gateway를 뺀 포트의 `127.0.0.1` 바인딩, Redis 볼륨·AOF, 로그 로테이션을 확인하고 어기면 종료 코드 1). 다른 파일 검사는 `sh infra/compose_check.sh -f <파일>`. CI(`ci-python.yml`의 `compose-check` job)에서도 돈다. 검사 자체의 테스트는 `sh infra/compose_check_test.sh`(임시 사본 변이, jq 1.7·1.8 모두 동작)
- 학습 전에 5를 호출해도 `strategy=popularity`로 200입니다. 학습을 다시 해도 recommend를 재시작할 필요가 없습니다(요청마다 `rc:model:current`를 읽음)
- 학습 결과 확인: `curl -s -X POST localhost:8001/internal/v1/rank -H 'X-User-Id: 1000000' -H 'Content-Type: application/json' -d '{"candidateIds":[13,17,19]}'` 의 `modelRunId`
- 합성 유저에게 이벤트가 없으면 `als`가 나오지 않습니다. 그때는 rc DB에서 `SELECT user_id FROM interaction LIMIT 1`로 고르세요.
- API를 GUI로 확인하려면 [Bruno](https://www.usebruno.com/)에서 `bruno/` 폴더를 컬렉션으로 열고 환경 `local`을 고르세요 (auth 가입→로그인→갱신, place 조회/추천, recommend 내부 API, 헬스체크, gateway 경유). CLI: `cd bruno && npx @usebruno/cli run --env local -r --env-var devToken=$DEV` (`gateway/4`가 개발 토큰을 쓴다. gateway 폴더만: `npx @usebruno/cli run gateway --env local --env-var devToken=$DEV`)

### iOS 앱
Xcode, `brew install xcodegen`이 필요합니다. 백엔드는 위처럼 로컬 gateway(`localhost:9000`)를 띄워 두고 씁니다.

```bash
cd front
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # NAVER_MAP_CLIENT_ID 입력 (없어도 빌드·테스트는 됨)
sh scripts/test.sh                                           # XcodeGen 생성 + Core swift test + 앱 xcodebuild test
```
NCP 콘솔 Maps 애플리케이션에 iOS Bundle ID `com.llamaw.tastile`을 등록해야 지도가 뜹니다. iOS는 CI 없이 로컬 테스트 결과를 PR에 붙입니다. 자세한 내용은 [front/README.md](front/README.md)

### 관측 (7일차, Grafana)
로그(Loki)와 k6 지표(Prometheus)를 Grafana 대시보드 하나로 본다. 앱과 별도 `obs` profile이라 필요할 때만 켠다.

```bash
docker compose --env-file .env.dev --profile app --profile obs up -d --wait
sh infra/observability/smoke.sh
open http://127.0.0.1:3000/d/tastile        # 익명 Admin (127.0.0.1에만 열림)
```

- 모든 서비스가 JSON 한 줄 로그를 남긴다(`requestId`, `message="request completed"`, `durationMs` 등). 대시보드 `요청 id` 칸에 응답 헤더 `X-Request-Id`를 넣으면 gateway → place → recommend → worker 로그를 이어 본다
- 패널: 요청 수·4xx/5xx·p95, 타일 캐시 적중률, 추천 전략(als/popularity) 비율, 추천 폴백, worker 처리량·지연, k6 처리량·p95·에러율. 구성과 주의점은 [infra/observability/README.md](infra/observability/README.md)
- gateway(Kong)는 워커 2개로 돈다(`KONG_NGINX_WORKER_PROCESSES=2`, 메모리 약 1GiB → 약 180MiB)

## 리포 구조
```
seoul_restaurant_recsys_auth/       auth (FastAPI)
seoul_restaurant_recsys_place/      place (Kotlin, Spring Boot)
seoul_restaurant_recsys_rc/         recommend API + worker + ALS 학습 배치 (FastAPI)
front/                              iOS 앱 (SwiftUI, XcodeGen, TastileCore 패키지)
web/                                웹 지도 페이지 (nginx 정적)
gateway/                            Kong 선언형 설정, smoke 테스트
spec/{plan, convention, features}   기획서, 규약, 기능 스펙
contracts/                          OpenAPI, 이벤트 스키마
infra/postgres/init.sql             서비스별 DB(auth, place, rc) 생성, PostGIS 확장
data/                               음식점 적재, 합성 데이터 생성기
infra/observability/                Loki, Alloy, Prometheus, Grafana 설정과 대시보드 생성기 (obs profile)
loadtest/                           k6 시나리오와 결과
bruno/                              API 컬렉션 (GUI 확인용)
docs/                               README 이미지, 디자인 시안
docker-compose.yml
```
