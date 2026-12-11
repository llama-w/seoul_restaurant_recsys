# 화면 기준 개인화 추천 (`/api/v1/places/recommend`)

- 서비스: place
- 관련 일차: 4일차 (2/3). recommend 쪽은 [recommend-rank-api.md](recommend-rank-api.md), 기동 구성은 [infra-compose-fullstack.md](infra-compose-fullstack.md)
- 상태: 승인 (2026-11-12)
- 선행: [place-bbox-search.md](place-bbox-search.md) (bbox 후보 조회, 인기순 정의), 계약 [contracts/openapi/recommend-internal.yml](../../contracts/openapi/recommend-internal.yml)

> **2026-12-11**: 기본 추천은 [place-taste-recommend.md](place-taste-recommend.md)(취향 + 거리 + 평판, place 안에서 끝남)로 바뀌었다. 이 문서의 recommend 호출·폴백·`applyRanking`은 설정 `place.recommend.engine=als`(환경변수 `PLACE_RECOMMEND_ENGINE`)일 때만 쓴다. `engine=taste`(기본)는 recommend를 부르지 않는다. 두 방식 모두 후보 5000곳은 리뷰 수가 같으면 **화면 가운데에서 가까운 순**으로 고른다(전에는 `id` 순). `/places`(bbox 조회·타일)의 순서는 그대로 `id` 순이다.

## 목적
지도 화면(bbox) 안의 음식점을 유저 취향 순으로 돌려준다. place가 PostGIS로 후보를 고르고 recommend에 정렬을 맡기며, 신규 유저·비로그인·recommend 장애일 때는 place의 인기순으로 응답한다. 4일차 완료 기준 "화면 기준 개인화 추천 동작".

## 동작
### 입력
`GET /api/v1/places/recommend?bbox={minLng},{minLat},{maxLng},{maxLat}&limit={n}`, 헤더 `X-User-Id`(선택)

| 입력 | 필수 | 규칙 |
|---|---|---|
| bbox | O | bbox 조회와 같은 규칙과 오류 (`BoundingBox` 재사용) |
| limit | X | 1~200 정수, 기본 50 (bbox 조회와 같음) |
| `X-User-Id` | X | 있으면 양의 정수(1 이상 `Long`). 없으면 비로그인으로 보고 인기순 |

`category`(업종 코드 1개, 선택)는 [place-category-recommend.md](place-category-recommend.md)에서 더했다 (2026-12-11). 처음에는 받지 않았다(기획서 8절 API 초안에 없음).

### 흐름
1. 입력 검증 (bbox → limit → `X-User-Id` 순, 첫 오류로 응답)
2. **후보 조회**: 기존 `PlaceQueryPort.findActiveInBbox(bbox, category = null, limit = 후보 상한)`. 즉 bbox 안 영업 중 음식점을 **인기순**(`reviewCount desc, id asc`)으로 최대 5000개 (`place.recommend.candidate-limit`, 기본 5000. 2026-12-11 500 → 5000, [place-recommend-candidates.md](place-recommend-candidates.md))
3. 후보가 0개이면 recommend를 호출하지 않고 `strategy = popularity`, 빈 `items`
4. `X-User-Id`가 없으면 recommend를 호출하지 않고 `strategy = popularity`, 후보 앞 `limit`개
5. 있으면 `RankingPort.rank(userId, candidateIds)` 호출 (후보 ID를 인기순 그대로 전달, `X-User-Id`와 `X-Request-Id` 헤더 전달)
6. 결과 순서로 후보를 재배열한 뒤 앞 `limit`개를 응답. `strategy`는 recommend가 준 값(`als` 또는 `popularity`)
7. recommend 호출이 실패하면(아래) `strategy = popularity`, 후보 앞 `limit`개. 로그 `WARN`에 사유(timeout/connect/status/invalid-body)와 `requestId`를 남긴다

### 인기순 (폴백 기준)
- 정의: `restaurant_stat.review_count` 내림차순, 동률이면 `id` 오름차순. **bbox 조회와 같은 정의, 같은 쿼리**를 쓴다 (db-design "핵심 쿼리: 인기순")
- 계산 위치: place (자기 DB). recommend가 죽어도 place 단독으로 계산할 수 있어야 하기 때문
- 콜드 스타트(recommend가 `popularity` 응답)와 장애 폴백의 결과가 같다: recommend는 콜드 스타트일 때 입력 순서를 그대로 돌려준다
- 주의: 지금 개발 DB는 `restaurant_stat`이 비어 있어(합성 이벤트는 rc에만 적재, data-sim-load 비범위) 인기순이 사실상 `id` 순이다. 승인 질문 1번

### recommend 호출 어댑터 (`RecommendHttpAdapter`)
- Spring `RestClient` (spring-boot-starter-webmvc에 포함, 새 의존성 없음), JDK `HttpClient` 요청 팩토리
- 설정: `place.recommend.base-url`(환경변수 `RECOMMEND_BASE_URL`, 기본 `http://localhost:8001`), `connect-timeout` 100ms, `read-timeout` 300ms
- **재시도 없음**: 지도 이동마다 오는 요청이라 재시도로 지연을 늘리는 것보다 바로 인기순이 낫다
- 실패로 보는 경우 (모두 폴백): 연결 실패, 타임아웃, 2xx가 아닌 상태(400 포함), 본문 파싱 실패, `strategy`가 알 수 없는 값
- 실패 처리(폴백)는 어댑터 안에서 한다 (`architecture.md`: 타임아웃/폴백은 그 adapter 안). 어댑터는 실패 시 `Ranking(POPULARITY, 입력 ID 그대로)`를 돌려주고 예외를 밖으로 던지지 않는다
- 서킷 브레이커는 이번 범위에서 넣지 않는다 (승인 질문 2번)

### 재배열 규칙 (domain 순수 함수 `applyRanking`)
- `rankedIds` 순서대로 후보를 놓는다
- `rankedIds`에 있지만 후보에 없는 ID는 무시한다
- 후보에 있지만 `rankedIds`에 없는 음식점은 원래(인기) 순서대로 뒤에 붙인다
- 즉 recommend가 계약을 어겨도 응답은 항상 후보의 순열이다

## API
`GET /api/v1/places/recommend`

응답 `200` (공통 래퍼):
```json
{
  "code": 200,
  "result": {
    "strategy": "als",
    "items": [
      { "id": 205, "name": "예시식당", "category": "KOREAN", "lat": 37.5665, "lng": 126.9780, "reviewCount": 120, "ratingAvg": 4.35 }
    ]
  }
}
```
- `items` 원소는 bbox 조회와 같은 모양(`PlaceResponse` 재사용). 점수는 내리지 않는다
- `strategy`: `als`(개인화) | `popularity`(비로그인, 신규 유저, recommend 장애) | `preference`(12일차, 인기순 바탕에 최애 음식을 2:1로 섞음). 장애 여부는 응답에 구분하지 않고 로그로만 남긴다
- 음식 취향 반영(싫은 음식 제외, 리뷰 5건 미만 최애 2:1)은 [user-onboarding.md](user-onboarding.md) "추천에 반영"을 따른다. 최애가 후보 상한 밖에 있어도 나오도록 최애 소분류만 `limit`개를 따로 불러와 합친다. 화면에 최애가 하나도 없으면 `strategy`는 바뀌지 않는다

| 상태 | errorCode | 조건 |
|---|---|---|
| 400 | `PLACE_INVALID_BBOX` | bbox 조회와 같음 |
| 400 | `PLACE_INVALID_LIMIT` | bbox 조회와 같음 |
| 400 | `PLACE_INVALID_USER_ID` | `X-User-Id`가 있는데 정수가 아니거나 1 미만 |
| 500 | `PLACE_INTERNAL_ERROR` | 예상하지 못한 예외 (recommend 장애는 여기에 해당하지 않음, 200 폴백) |

## 인수 조건
### domain (순수 단위)
- [ ] Given 후보 `[A, B, C]`(인기순)와 `rankedIds [C, A, B]` When `applyRanking` Then `[C, A, B]`
- [ ] Given `rankedIds [C, X]`(X는 후보에 없음) Then `[C, A, B]` (X 무시, 빠진 A·B는 원래 순서로 뒤에)
- [ ] Given 빈 `rankedIds` Then 후보 순서 그대로
- [ ] Given `rankedIds`에 같은 ID가 두 번 Then 결과에 한 번만 나온다

### application (port out fake)
- [ ] Given 후보 3개, `X-User-Id` 없음 When 추천하면 Then `RankingPort`가 호출되지 않고 `strategy=popularity`, 후보 순서 그대로
- [ ] Given 후보 0개, `X-User-Id=7` Then `RankingPort`가 호출되지 않고 빈 결과, `popularity`
- [ ] Given `X-User-Id=7` When 추천하면 Then `PlaceQueryPort`가 `category=null`, `limit=5000`으로 호출되고 `RankingPort`에 후보 ID가 인기순 그대로 전달된다
- [ ] Given `RankingPort`가 `(ALS, [C, A, B])` Then 결과가 `[C, A, B]`이고 `strategy=als`
- [ ] Given 후보 300개, `limit=50` Then 재배열 후 앞 50개만 반환된다
- [ ] Given 설정 `candidate-limit=2` Then `PlaceQueryPort`가 `limit=2`로 호출된다

### adapter out (`MockRestServiceServer` 또는 로컬 HTTP 스텁, DB 불필요)
- [ ] Given recommend가 계약 예시 응답(`contracts/openapi/recommend-internal.yml`의 `examples`를 파일에서 읽음) When 호출하면 Then `Ranking(ALS, rankedIds)`로 변환된다
- [ ] Given 호출 When 요청을 검사하면 Then `POST {base}/internal/v1/rank`, 헤더 `X-User-Id`와 `X-Request-Id`, 본문 `{"candidateIds":[...]}`가 순서 그대로다
- [ ] Given recommend가 `503`, `500`, `400` 각각 Then 예외 없이 `Ranking(POPULARITY, 입력 순서)`
- [ ] Given recommend가 read-timeout보다 늦게 응답(스텁 지연 1초) Then 약 300ms 안에 `Ranking(POPULARITY, 입력 순서)`가 반환된다 (재시도 없음: 요청 1회)
- [ ] Given 연결 거부(닫힌 포트) Then `Ranking(POPULARITY, 입력 순서)`
- [ ] Given 본문이 JSON이 아님 / `strategy: "foo"` Then `Ranking(POPULARITY, 입력 순서)`

### adapter in (MockMvc 슬라이스, 유스케이스 fake)
- [ ] Given 정상 요청 Then `200`, `code == 200`, `result.strategy`와 `result.items`(bbox 조회와 같은 필드)
- [ ] Given 잘못된 bbox/limit Then bbox 조회와 같은 400 오류 코드
- [ ] Given `X-User-Id: abc`, `0`, `-3` 각각 Then `400 PLACE_INVALID_USER_ID`
- [ ] Given `X-User-Id` 없음 Then 400이 아니라 `200`이다
- [ ] Given `X-Request-Id: r-1` Then 응답 헤더 `X-Request-Id: r-1` (기존 필터)

### 통합 (Testcontainers PostGIS + recommend 스텁)
- [ ] Given bbox 안팎/영업·폐업 fixture와 recommend 스텁이 bbox 안 후보를 역순으로 돌려줄 때 When `GET /api/v1/places/recommend`(X-User-Id 있음) Then bbox 안 영업 중 음식점만 역순으로, `strategy=als`
- [ ] Given 같은 fixture, recommend 스텁 없음(연결 거부) Then `200`, `strategy=popularity`, 순서가 `GET /api/v1/places`(같은 bbox, limit)와 같다

### 종단 확인 (수동, infra-compose-fullstack의 실행 순서)
- [ ] Given 학습 완료 상태에서 합성 유저 ID When curl Then `strategy=als`이고 같은 bbox의 `/api/v1/places` 순서와 다르다
- [ ] Given 합성 명부에 없는 유저 ID(예: `1`) Then `strategy=popularity`
- [ ] Given `docker compose stop recommend` 후 같은 요청 Then `200`, `strategy=popularity`, 응답 시간이 1초 미만

## 구현 범위 (헥사고날)
| 계층 | 구성 |
|---|---|
| domain | `RankingStrategy`(ALS, POPULARITY), `Ranking(strategy, rankedIds)`, `applyRanking(candidates, rankedIds)` |
| application | port in `RecommendPlacesUseCase`(+ `RecommendPlacesQuery(bbox, limit, userId?)`), port out `RankingPort`, 서비스 `RecommendPlacesService`. `PlaceQueryPort`는 그대로 재사용 |
| adapter in | `PlaceController`에 `GET /recommend` 추가 (또는 같은 패키지의 별도 컨트롤러), 응답 DTO `PlaceRecommendResponse(strategy, items)` |
| adapter out | `adapter/out/client/RecommendHttpAdapter` (RestClient, 타임아웃, 폴백) |
| config | `RecommendClientProperties`(`place.recommend.*`), `UseCaseConfig`에 빈 등록 |

`X-Request-Id`는 기존 `RequestIdFilter`가 MDC에 넣은 값을 어댑터가 읽어 전달한다.

## 비범위
- 서킷 브레이커(Resilience4j), 재시도, 벌크헤드 (승인 질문 2번)
- `category` 필터(→ [place-category-recommend.md](place-category-recommend.md)에서 더함), 페이지네이션, 점수 노출, 거리 보정
- 타일/줌 기반 후보 집계와 후보 캐시 (6일차), JWT 검증 (5일차)
- `restaurant_stat` 채우기 (승인 질문 1번), 리뷰 등록
- 응답에 폴백 사유 노출

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 인기순은 place의 `restaurant_stat.review_count`로 place가 계산 | recommend 장애 시 place 단독 폴백이 가능해야 한다. 이미 bbox 조회에 같은 정렬과 쿼리가 있다 | recommend가 rank 응답에 인기순을 계산해 줌(장애 시 쓸 수 없음), place가 매번 `review` 집계(테이블 없음, 비쌈) |
| 후보 상한 500, 인기순 상위에서 자름 (2026-12-11 5000으로 대체, [place-recommend-candidates.md](place-recommend-candidates.md)) | 기획서 5절 "후보가 수백 개 수준". 줌아웃 시 수천 개여도 쿼리·전송·내적 비용이 고정된다. 인기 하위는 개인화로도 상위 50에 오를 가능성이 낮다고 본다(확신 약함) | 상한 없음(줌아웃 시 수만 개), 1000(계약 상한과 같게, 이득 불확실), 무작위 표본 |
| 응답 `limit` 기본 50, 최대 200 | bbox 조회와 같은 규칙이라 프론트가 두 API를 같게 다룬다 | 추천 전용 기본값 20 |
| 비로그인(`X-User-Id` 없음)은 200 인기순 | 기획서 2절 "신규 유저는 인기순"의 연장. 5일차 게이트웨이가 이 경로를 인증 필수로 막을지는 그때 정한다 | 401(지금은 게이트웨이가 없어 테스트만 번거로움) |
| 응답에 `strategy` 표시 | 개인화가 실제로 적용됐는지 클라이언트·수동 확인·7일차 수치에서 구분 | 표시 안 함(종단 확인 불가), 폴백 사유까지 노출(내부 상태 노출) |
| 연결 100ms / 읽기 300ms, 재시도 없음 | rank는 Redis 3왕복 + 내적으로 수 ms 예상. 300ms면 지연의 상한이 분명하고 폴백 응답 전체가 1초 안에 끝난다 | 1~2초(장애 때 지도가 멈춤), 재시도 1회(지연 2배, 장애 시 부하 증폭) |
| 폴백은 어댑터 안, 포트는 예외를 던지지 않음 | `architecture.md` 규칙. 서비스는 "정렬 결과"만 알고 장애를 모른다 | 서비스에서 예외 처리(HTTP 세부가 application으로 샘) |
| recommend 400도 폴백 | 사용자 입장에서 정렬 실패는 인기순이면 충분하다. 원인은 WARN 로그로 남긴다 | 400은 place 500으로 전파(계약 위반이 사용자 오류로 보임) |
| `RestClient` + JDK HttpClient | 새 의존성 없음, 타임아웃 설정 가능 | WebClient(리액티브 의존성), OpenFeign |

승인 질문 번호는 [recommend-rank-api.md](recommend-rank-api.md#승인-질문-4일차-스펙-3개-공통-번호)의 공통 목록이다.

## 확신이 약한 부분
- (2026-12-11 상한 5000으로 대체) 후보 500개 상한이 추천 품질을 얼마나 깎는지 측정하지 않았다. 오프라인 평가의 화면 프로토콜은 상한 없이 화면 전체를 후보로 썼다
- 타임아웃 값은 로컬 compose 기준 추정이다. 7일차 부하 테스트에서 p95를 보고 조정한다
- JDK `HttpClient` 요청 팩토리의 read-timeout이 Spring Boot 4.1 `RestClient`에서 응답 본문 전체 수신까지를 덮는지 구현 시 확인해야 한다 (어댑터 타임아웃 인수 조건이 이를 검증)
