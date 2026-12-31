# Tastile — 서울 맛집 일기와 개인화 추천

Tastile(앱 표시 이름: 맛집기행)은 다녀온 맛집을 일기로 남기고, 내 취향에 맞는 서울 음식점을 추천하는 앱이다.
일기는 항상 나만 본다. 남과 나누는 것은 공개한 맛집 리스트뿐이다.
백엔드는 서비스 3개와 gateway로 나눈 MSA다. 클라이언트는 iOS 앱과 웹 지도 페이지다.
이름은 취향(taste)과 지도 타일(tile)에서 땄다. 1주일 MVP로 시작해 포트폴리오로 다듬고 있다.

## 한눈에 보기

| 항목 | 내용 |
|---|---|
| 하는 일 | 다녀온 가게를 날짜별 일기로 남긴다. 일기의 별점이 취향이 되어 다음 추천이 바뀐다 |
| 백엔드 | auth(FastAPI), place(Kotlin·Spring Boot·PostGIS), recommend(FastAPI·ALS), gateway(Kong) |
| 이벤트 | 반영 별점 변경과 회원 탈퇴 이벤트를 Redis Streams로 보낸다 |
| 클라이언트 | iOS 앱(SwiftUI, 네이버 지도), 웹 지도 페이지(네이버 지도 JS) |
| 데이터 | 음식점은 공공데이터(소상공인 상가정보)만 쓴다. 가짜 리뷰는 넣지 않는다. 운영의 공개 리스트에는 시연용 합성 데이터가 있다: 가짜 사용자 1,000명, 리스트 2,000개, 좋아요 19,996개 ([출처 리포트](data/sample_content/REPORT.md)). 실제 이용자 수가 아니다 |
| 검증 | 백엔드는 PR마다 GitHub Actions로 테스트한다. iOS는 로컬 테스트 결과를 PR에 붙인다 |
| 지금 상태 | v0.4. 백엔드, 관측(Grafana), 부하 테스트(k6), iOS 앱(일기장, 서울 정복판, 맛집 리스트, 지도)을 만들었다. 백엔드는 AWS Lightsail 2GB 서버 1대에서 운영 중이다(Terraform, docker compose). Apple 로그인과 앱 안 계정 삭제도 끝났다 |
| 다음 | TestFlight → 2027년 1월 App Store |

## 서비스

| 서비스 | 폴더 | 스택 | 맡은 일 |
|---|---|---|---|
| auth | `seoul_restaurant_recsys_auth` | Python, FastAPI | 가입, 로그인(이메일·카카오·Apple), JWT 발급, 회원 탈퇴 |
| place | `seoul_restaurant_recsys_place` | Kotlin, Spring Boot 4.1, PostGIS | 음식점 조회, 지도 영역 검색, 추천 순서, 방문 일기, 즐겨찾기, 공개 맛집 리스트 |
| recommend | `seoul_restaurant_recsys_rc` | Python, FastAPI, implicit(ALS), Redis | ALS 학습, 후보 재정렬 (선택 엔진) |
| recommend-worker | `seoul_restaurant_recsys_rc` | Python, Redis Streams | 별점 이벤트를 받아 유저 벡터를 바로 고치고, 탈퇴 이벤트를 받아 데이터를 지운다 |
| gateway | `gateway/` | Kong | 경로 연결, JWT 확인 |
| iOS 앱 | `front/` | Swift, SwiftUI, 네이버 지도 iOS SDK | 맛집 리스트, 지도, 일기장(서울 정복판), 로그인, 가게 상세 |
| 웹 지도 | `web/` | HTML/JS, 네이버 지도 JS v3, nginx | 지도 위 추천·타일 시연 (`/map`) |

## 화면

<p>
  <img src="docs/img/ios-diary-board.png" width="260" alt="일기장: 나의 서울 정복 판. 다녀온 구 5곳이 진한 정도로 칠해져 있고, 아래에 날짜별 일기 카드가 있다">
  <img src="docs/img/ios-diary-gu-board.png" width="260" alt="마포구를 누른 구 판: ‹ 서울, 마포구 · 다녀온 곳 4곳 · 정복 3/16동, 동을 진한 정도로 칠한 그림">
  <img src="docs/img/ios-lists-home.png" width="260" alt="맛집 리스트 탭: 검색창, 동네 칩, 내 취향 맛집 카드, 다른 사람의 공개 맛집 리스트">
</p>

*왼쪽: 일기장의 서울 정복 판. 가운데: 구를 누르면 그 구의 동이 보인다. 오른쪽: 맛집 리스트 탭. 세 장 모두 UI 테스트용 가짜 서버 데이터로 찍었다*

| 화면 | 하는 일 | 스펙 |
|---|---|---|
| 맛집 리스트 (첫 탭) | 주소·역·가게 검색, 동네 칩, `취향`/`인기` 추천, 다른 사람의 공개 맛집 리스트 | [front-list-first](spec/features/front-list-first.md) |
| 지도 | 화면 안 추천을 핀과 목록으로 보여 준다. 위치 권한은 이 탭을 열 때만 묻는다 | [front-trip-look](spec/features/front-trip-look.md) |
| 일기장 | 먹 등급, 서울 정복 판(구 → 동), `일기 \| 즐겨찾기`, `+ 일기 쓰기` | [front-visit-diary](spec/features/front-visit-diary.md), [front-conquest-dong](spec/features/front-conquest-dong.md) |
| 가게 상세·일기 쓰기 | 평점, 메뉴, 주소와 `네이버 지도에서 보기`. 날짜·별점·한 줄로 일기를 쓴다 | [place-visit-diary](spec/features/place-visit-diary.md) |
| 로그인·온보딩 | 이메일·카카오·Apple로 로그인한다. 좋아하는 음식을 고른다 | [front-ios-mvp](spec/features/front-ios-mvp.md), [auth-apple-login](spec/features/auth-apple-login.md) |

- **일기**는 같은 가게를 여러 번 쓸 수 있고 항상 비공개다. 가게 평균 별점은 사람마다 가장 최근 방문 1개로 계산한다.
- **먹 등급**은 다녀온 가게 수로 정한다. 🍼 먹린이(0) → 🍙 먹새내기(1) → 🔥 먹고수(3) → 😋 맛잘알(10) → 👑 먹신(30).
- **서울 정복 판**은 가게 좌표로 구와 동을 정한다. 경계 데이터 출처는 [front/THIRD_PARTY_NOTICES.md](front/THIRD_PARTY_NOTICES.md)에 있다.
- 실행 방법과 앱 구조는 [front/README.md](front/README.md)에 있다. 웹 지도 페이지 화면은 [docs/local-run.md](docs/local-run.md#7-웹-지도-페이지)에 있다.

## 요청 하나가 흐르는 길

### 흐름 A: 지도 추천 요청

앱이 지도를 움직이면 아래 순서로 추천이 돌아온다.

1. 앱이 0.3초 기다린 뒤 `GET /api/v1/places/recommend?bbox=…`를 gateway(포트 9000)로 보낸다. bbox는 지도 화면의 네 모서리 좌표다.
2. Kong이 JWT를 확인한다. Kong이 토큰의 유저 id를 `X-User-Id` 헤더로 넣는다. 토큰이 없으면 비로그인으로 넘긴다. (`gateway/kong.yml.tmpl`)
3. place가 요청을 받고 bbox와 limit을 검사한다. (`PlaceRecommendController.kt:recommend`)
4. place가 유저의 취향을 만든다. 취향은 온보딩에서 고른 음식과 내 일기 별점에서 나온다. (`RecommendPlacesService.kt:loadTasteProfile`, `TasteScore.kt:TasteProfile.of`)
5. place가 PostGIS 공간 인덱스로 bbox 안 음식점 후보를 찾는다. (`PlacePersistenceAdapter.kt:findActiveInBbox`)
6. place가 후보마다 점수를 매긴다. 점수는 `0.6 × 취향 + 0.15 × 평판`이다. 같은 점수끼리는 화면 곳곳에 퍼지게 놓는다. (`TasteScore.kt:rankByTaste`)
7. place가 상위 N개와 전략 이름을 돌려준다. 취향이 있으면 `preference`, 없으면 `popularity`다.

NOTE: 기본 엔진(`taste`)은 recommend를 부르지 않는다. 그래서 이용자가 한 명이어도 추천이 동작한다. `PLACE_RECOMMEND_ENGINE=als`로 띄우면 5번 다음에 place가 recommend에 재정렬을 맡긴다(`RecommendHttpAdapter.kt:rank`). recommend가 죽으면 place가 인기순으로 돌아간다.

### 흐름 B: 일기 쓰기 → 취향 반영

1. 앱이 `POST /api/v1/places/{id}/reviews`를 보낸다. API 이름은 리뷰지만, 화면에서는 방문 일기다.
2. place가 일기, 가게 통계, 태그를 한 트랜잭션으로 저장한다. (`CreateReviewService.kt:create`)
3. 그 가게의 반영 별점(가장 최근 방문의 별점)이 바뀌면 place가 커밋 뒤에 Redis 스트림 `place.visit-rating-changed`에 이벤트를 넣는다. 발행이 실패해도 일기 저장은 성공한다. (`VisitRatingStreamPublisher.kt:publish`)
4. place가 그 가게가 들어 있는 지도 타일 캐시를 지운다.
5. recommend-worker가 소비자 그룹으로 이벤트를 읽는다. (`consumer.py:handle`)
6. recommend-worker가 이벤트를 `interaction` 테이블에 저장하고, 그 유저 벡터만 다시 계산한다. 아이템 벡터는 그대로 둔다(fold-in). (`apply_review_event.py:apply`, `fold_in.py:fold_in`)
7. recommend-worker가 처리 확인(`XACK`)을 보낸다. 같은 이벤트가 두 번 와도 `eventId`로 한 번만 반영한다.

NOTE: 기본 엔진에서는 place가 일기를 직접 읽는다. 그래서 첫 5점 일기 직후의 추천이 바로 `preference`로 바뀐다.

## 구조

```mermaid
flowchart LR
  IOS[iOS 앱<br/>SwiftUI + 네이버 지도 SDK] --> GW[gateway: Kong]
  C[웹 지도 페이지<br/>네이버 지도 JS v3] --> GW
  GW -->|/map| WEB[web<br/>nginx 정적]
  GW --> AUTH[auth<br/>FastAPI]
  GW --> PLACE[place<br/>Kotlin / Spring]
  PLACE -->|후보 재정렬 요청| REC[recommend-api<br/>FastAPI]
  PLACE -.->|별점 이벤트| EV{{Redis Streams<br/>place.visit-rating-changed}}
  EV -.-> W[recommend-worker]
  AUTH -.->|탈퇴 이벤트| EV2{{Redis Streams<br/>auth.user-deleted}}
  EV2 -.-> W
  EV2 -.-> PLACE
  AUTH --> DB1[(DB: auth)]
  PLACE --> DB2[(DB: place<br/>PostGIS)]
  W --> DB3[(DB: rc)]
  W --> R[(Redis<br/>벡터 / 타일 캐시)]
  REC --> R
  B[학습 배치 ALS] --> R
  DB3 --> B
```

- Postgres 하나에 서비스별 데이터베이스(`auth`, `place`, `rc`)를 따로 만든다. 서비스는 다른 서비스의 DB를 읽지 않는다.
- gateway가 JWT를 확인한다. 내부 서비스는 `X-User-Id` 헤더로만 유저를 안다.
- 별점 이벤트는 처음에 Kafka로 보냈다. 2026-12에 메모리 예산 때문에 Redis Streams로 바꿨다.
- 회원 탈퇴는 auth가 계정을 지우고, 아웃박스를 거쳐 이벤트를 보내 place와 recommend의 데이터까지 지운다 ([스펙](spec/features/auth-account-deletion.md)).

각 서비스는 헥사고날 구조를 따른다. domain은 프레임워크를 import하지 않는다. adapter끼리 서로 부르지 않는다.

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

## 결정과 이유

| 결정 | 다른 선택지 | 고른 이유 |
|---|---|---|
| 서비스별 **데이터베이스** 분리 | 스키마만 분리 | 스키마 분리는 조인이 되므로 규칙으로만 막힌다. 데이터베이스를 나누면 조인 자체가 안 된다 |
| 통계를 `restaurant_stat`으로 분리 | `restaurant`에 컬럼 추가 | 자주 바뀌는 값을 기준 데이터와 떼어 둔다. 통계가 틀어지면 다시 집계해 복구한다 |
| OpenAPI yml 하나로 API 문서 통일 | Spring REST Docs | 언어가 셋이라 문서 체계를 하나로 맞춘다 |
| Kafka → **Redis Streams** | Kafka 유지 | 배포 목표가 2GB VM이다. 발행·소비를 port 뒤에 둬서 어댑터만 바꿨고, 메모리가 약 380MiB 줄었다 ([근거](spec/features/infra-redis-streams-events.md)) |
| 기본 추천을 취향 점수(`taste`)로 | ALS를 기본으로 | ALS는 실제 이용자 기록이 많아야 쓸모 있다. 실제 회원 100명이 각각 5곳 이상 기록하면 다시 본다 ([근거](spec/features/place-taste-recommend.md)) |
| 영속성: 기본 ORM, 공간·집계 쿼리는 SQL 직접 | 모두 ORM | PostGIS·집계는 쿼리가 핵심이라 SQL로 쓴다. 어느 쪽이든 port 뒤에 숨긴다 |

## 수치

> **합성 데이터, 개발 PC 1대 기준** (Apple M5 Pro, Docker VM 15 CPU·11.7GiB, 같은 VM에서 k6 실행). 측정마다 처리량이 20~50% 달라서, 부하 값은 2026-12-03 한 세션에서 이어서 잰 값만 쓴다. 명령과 원본은 [loadtest/README.md](loadtest/README.md), 스펙은 [docs-portfolio-metrics](spec/features/docs-portfolio-metrics.md).

| 항목 | 값 | 조건 | 출처 |
|---|---|---|---|
| 데이터 규모 | 음식점 11,371건(활성, **합성**. 실데이터 0건), 합성 유저 10,000명(이벤트가 있는 유저 전체 10,026명), 이벤트 544,177건 | 2026-12-03 | [results/data-size-1203.md](loadtest/results/data-size-1203.md) |
| 추천 정확도 | precision@10 / recall@10 / NDCG@10 — ALS 0.0133 / 0.1042 / 0.0513, 인기순 0.0043 / 0.0332 / 0.0159, 거리순 0.0122 / 0.1056 / 0.0505 | 화면(screen) 평균, 시간순 80/20 분할, `model_run` id 2 (3일차 평가, 재평가 없음) | [results/model-run-2-report.md](loadtest/results/model-run-2-report.md) |
| 공간 검색 | 인덱스 사용 / 미사용 중앙값: 줌 15 0.110 / 0.944ms, 줌 13 0.624 / 1.164ms, 서울 전체 2.361 / 2.335ms (서울 전체는 플래너가 인덱스 대신 Seq Scan을 고름) | `EXPLAIN (ANALYZE, BUFFERS)` 5회 중앙값, place SQL과 같은 쿼리 `limit 50`, 미사용은 세션 설정으로만 끔 | `sh loadtest/bbox_index.sh`, [results/bbox-index-1203.md](loadtest/results/bbox-index-1203.md) |
| 추천 API | **VU 50: 544.6 req/s, p95 135.50ms, 에러율 0%** (VU 10: 491.42 req/s, p95 30.72ms / VU 30: 494.18 req/s, p95 97.97ms, 모두 에러 0%) | gateway 경유, Kong 워커 2, 측정 2분, `model_run` 6(서빙), 가상 스레드 끔, 커밋 `f052baf` | [VU 10](loadtest/results/recommend-1203-2156.json), [VU 30](loadtest/results/recommend-1203-2159.json), [VU 50](loadtest/results/recommend-1203-2201.json) |
| 타일 캐시 | bbox API p50/p95 3.03/8.69ms 대 타일 API 3.20/8.76ms, 적중률 0.99989, HIT p95 8.76ms 대 MISS p95 10.69ms | 80/20 hot 분포, VU 30, 각 2분, 커밋 `f052baf` | [results/tiles-1203-2204.json](loadtest/results/tiles-1203-2204.json) |

**병목 해석**
- VU를 10에서 50으로 올려도 처리량은 약 490~545 req/s에 머문다. p95만 늘어난다.
- 이때 recommend CPU가 약 1.2코어에서 멈춘다. uvicorn 프로세스 1개인 recommend가 병목이다 ([cpu-1203](loadtest/results/cpu-1203.md)).
- 타일 캐시는 이 규모(1.1만 건)에서 bbox API보다 빠르지 않다. bbox 쿼리가 인덱스로 1ms 안에 끝나서 DB가 병목이 아니기 때문이다.
- 캐시 자체의 효과는 HIT과 MISS의 p95 차이(8.76 대 10.69ms)다.
- place 가상 스레드 끔/켬 측정은 [docs/local-run.md](docs/local-run.md#8-부록-place-가상-스레드-끔켬-측정)에 있다.

### 운영 서버 최적화 (2026-12-27)

> **운영 서버 기준** (AWS Lightsail 2GB, 2 vCPU, 실데이터 음식점 344,254곳). k6를 맥에서 돌려 `https://api.tastile.duckdns.org`에 **GET만** 보냈다. VU 3, 같은 시드라 전/후가 같은 요청 순서다. 명령은 [loadtest/README.md](loadtest/README.md#운영-서버-측정-읽기만), 스펙은 [infra-loadtest-prod](spec/features/infra-loadtest-prod.md).

| 대상 | 전 p50 / p95 | 후 p50 / p95 | 원인 → 수정 | 출처 |
|---|---|---|---|---|
| 지도 추천, 줌 11 (서울 대부분, 범위 안 112,032곳) | 6,013 / 7,529 ms | **380 / 956 ms** | 칸 퍼뜨리기 SQL이 범위 안 전부에 번호를 매김 → 고정 표본(1/16)만 계산 ([place-recommend-sample](spec/features/place-recommend-sample.md)). 남은 시간의 절반이 PostgreSQL JIT 컴파일 → place 연결에서 JIT 끔 | [전](loadtest/results/remote-zoom-before-1227-1925.json), [표본](loadtest/results/remote-zoom-after-1227-1939.json), [JIT 끔](loadtest/results/remote-zoom-jit-off-1227-2031.json) |
| 지도 추천, 줌 13 (구) | 479 / 898 ms | 360 / 722 ms | 같음 | 같음 |
| 검색 (키워드 10개, 절반이 2자) | 220 / 1,662 ms | **31 / 110 ms** | trigram 인덱스는 2자 검색어("국밥")에 못 쓰여 344,254행을 전부 읽음 → 2글자 조각·단어 앞부분 GIN 인덱스 ([place-search-bigram](spec/features/place-search-bigram.md)) | [전](loadtest/results/remote-search-before-1227-1956.json), [후](loadtest/results/remote-search-after-1227-2045.json) |

- 줌 11은 요청 하나로는 1.5초였지만 3명이 동시에 보내자 6초가 됐다. 요청이 줄을 서서 기다린 시간이다. 부하 테스트로만 보이는 문제였다
- 시간은 층마다 나눠 쟀다: 전체(k6·curl) → 서버 처리(place 요청 로그) → DB(`EXPLAIN ANALYZE`). 두 API 모두 DB가 거의 전부였다
- JIT: 같은 쿼리가 JIT 켬 1,056ms(컴파일 479ms), 끔 142ms. 운영 CPU가 느려 컴파일이 실제 계산보다 오래 걸렸다

![k6 부하 중 Grafana 대시보드 (recommend-1203-2201, VU 50)](docs/img/dashboard-k6-recommend-vu50.png)
*k6 부하 중 대시보드: VU 50 구간의 처리량·p95·에러율과 같은 기간의 로그 집계*

![requestId로 gateway·place·recommend 로그 추적](docs/img/request-trace.png)
*요청 추적: 응답 헤더 `X-Request-Id`를 대시보드 `요청 id`에 넣으면 gateway → place → recommend 로그가 함께 나온다*

## 빠른 시작

필요한 것: Docker, [uv](https://docs.astral.sh/uv/), JDK 25. iOS는 Xcode와 `xcodegen`도 필요하다.

1. 환경 파일을 만든다: `cp .env.example .env.dev`
2. auth 개발 키를 만든다: `(cd seoul_restaurant_recsys_auth && uv run python -m scripts.generate_dev_keys)`
3. 전체 스택을 띄운다: `docker compose --env-file .env.dev --profile app up -d --build --wait`
4. 지도 페이지를 연다: `open http://localhost:9000/map/`

WARNING: 처음 띄우면 음식점 데이터가 비어 있다. 음식점 적재, 학습, gateway 호출, 이벤트 확인, Grafana는 [docs/local-run.md](docs/local-run.md)를 따른다.

## 개발 방식

스펙을 먼저 쓰고(SDD), 실패하는 테스트를 먼저 쓴다(TDD). AI(Claude Code)는 이 규칙 안에서 구현을 돕는다. 사람이 스펙과 설계를 정하고, AI가 규칙에 맞춰 구현한다.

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
| 스펙이 기준 | [기획서](spec/plan/seoul-restaurant-recsys-plan.md), [DB 설계](spec/plan/db-design.md), [규약](spec/convention/README.md), [기능 스펙](spec/features/README.md)을 먼저 쓴다. 스펙과 다르게 만들려면 스펙부터 고친다 |
| AI 작업 규칙 | [CLAUDE.md](CLAUDE.md)에 SDD, TDD, 헥사고날, Git Flow, 비밀값 금지를 적어 둔다. AI는 매 세션 같은 규칙으로 일한다 |
| 사람의 역할 | 데이터 소스, DB 분리, 마이그레이션 도구 같은 설계를 대안과 비교해 직접 승인한다. 이유는 문서의 "결정 사항"에 남긴다 |
| 품질 게이트 | PR마다 GitHub Actions가 테스트와 린트를 돌린다(`ci-place`, `ci-python`). Testcontainers로 실제 PostGIS에서 테스트한다 |
| 협업 규약 | Git Flow(`main`/`develop`/`feature/*`), Conventional Commits. 모든 변경은 PR로 병합한다 |
| AI 에이전트 팀 | 팀장(사람과의 창구) → 개발자(TDD 구현) ⇄ QA(인수 조건 재실행, 변이 확인). 구현과 검증을 다른 세션으로 나눈다. 운영 기록: [team/](team/README.md) |

## 용어

| 용어 | 뜻 |
|---|---|
| bbox | 지도 화면의 사각 영역. 서쪽 경도, 남쪽 위도, 동쪽 경도, 북쪽 위도 4개 값 |
| PostGIS | 좌표 검색을 하는 PostgreSQL 확장. 공간 인덱스(GiST)로 영역 안 행을 빨리 찾는다 |
| 타일 | 지도를 줌 단계별 격자로 나눈 칸. 칸 단위로 결과를 Redis에 캐시한다 |
| ALS | 유저×가게 기록 행렬을 유저 벡터와 가게 벡터로 나누는 추천 알고리즘. 두 벡터의 내적이 추천 점수다 |
| fold-in | 전체를 다시 학습하지 않고, 새 기록이 생긴 유저의 벡터만 다시 계산하는 방법 |
| Redis Streams | Redis의 메시지 로그. 소비자 그룹으로 나눠 읽고, 처리하면 `XACK`로 확인한다 |
| PEL | 소비자가 읽었지만 아직 `XACK`하지 않은 메시지 목록. worker가 죽어도 메시지가 여기에 남는다 |
| Kong | API gateway. 경로 연결, JWT 확인, 헤더 정리를 맡는다 |
| VU, p95 | k6 가상 사용자 수, 요청 95%가 끝나는 응답 시간 |

## 문서
- [기획서](spec/plan/seoul-restaurant-recsys-plan.md)
- [규약](spec/convention/README.md): Git, API, 아키텍처, 코드 스타일
- [기능 스펙](spec/features/README.md)
- [로컬 실행 안내](docs/local-run.md)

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
