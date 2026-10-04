# 화면 bbox 음식점 조회

- 서비스: place
- 관련 일차: 1일차

## 목적
지도 화면(bbox) 안의 영업 중인 음식점을 인기순으로 돌려준다. 이후 개인화 추천(4일차)과 타일 캐시(6일차)의 기반이 되는 조회.

## 동작
- 입력: `bbox`(필수), `category`(선택), `limit`(선택, 기본 50)
- 정상: bbox 안에 있고 `is_active = true`인 음식점을 `reviewCount` 내림차순(동률이면 `id` 오름차순)으로 최대 `limit`개 반환
- 결과가 없으면 `200`과 빈 `items`
- 비로그인 허용 (인증 불필요). 개인화는 이 스펙의 범위가 아님
- 줌 레벨은 프론트(지도 라이브러리)가 다루며 이 API는 줌을 받지 않는다. 클러스터링과 레이어 표시도 프론트 몫

## API
`GET /api/v1/places?bbox={minLng},{minLat},{maxLng},{maxLat}&category={code}&limit={n}`

| 파라미터 | 필수 | 규칙 |
|---|---|---|
| bbox | O | 쉼표로 구분된 숫자 4개 `minLng,minLat,maxLng,maxLat` (SRID 4326, 경도 -180~180, 위도 -90~90, `min < max`) |
| category | X | `place.category.code` 중 하나 (예: `KOREAN`, `CAFE`) |
| limit | X | 1~200 정수, 기본 50 |

응답 `200` (공통 래퍼, [api.md](../convention/api.md)):
```json
{
  "code": 200,
  "result": {
    "items": [
      {
        "id": 101,
        "name": "예시식당",
        "category": "KOREAN",
        "lat": 37.5665,
        "lng": 126.9780,
        "reviewCount": 120,
        "ratingAvg": 4.35
      }
    ]
  }
}
```
- `ratingAvg`는 리뷰가 없으면 `null`, `reviewCount`는 `restaurant_stat`이 없어도 `0`
- 오류 응답은 `{"code": 400, "result": {"errorCode": "...", "message": "..."}}`

| 상태 | errorCode | 조건 |
|---|---|---|
| 400 | `PLACE_INVALID_BBOX` | 누락, 형식 오류, 범위 이탈, `min >= max` |
| 400 | `PLACE_INVALID_LIMIT` | 정수가 아니거나 1~200 밖 |
| 400 | `PLACE_INVALID_CATEGORY` | 존재하지 않는 category 코드 |
| 404 | `PLACE_NOT_FOUND` | 없는 경로 |
| 405 | `PLACE_METHOD_NOT_ALLOWED` | 허용되지 않는 메서드 |
| 500 | `PLACE_INTERNAL_ERROR` | 예상하지 못한 예외. 원인은 로그에만 남기고 응답에는 내부 정보를 싣지 않는다 |

## 인수 조건
- [ ] Given 음식점이 bbox 안팎에 있을 때 When 조회하면 Then bbox 안의 음식점만 반환된다 (경계선 위 포함)
- [ ] Given `is_active = false`인 음식점이 bbox 안에 있을 때 When 조회하면 Then 반환되지 않는다
- [ ] Given 리뷰 수가 다른 음식점들이 있을 때 When 조회하면 Then `reviewCount` 내림차순, 동률이면 `id` 오름차순이다
- [ ] Given `category=CAFE` When 조회하면 Then 해당 업종만 반환된다
- [ ] Given 후보가 `limit`보다 많을 때 When 조회하면 Then `limit`개만 반환된다 (`limit` 생략 시 50)
- [ ] Given `restaurant_stat`이 없는 음식점 When 조회하면 Then `reviewCount = 0`, `ratingAvg = null`로 반환된다
- [ ] Given bbox 안에 음식점이 없을 때 When 조회하면 Then `200`과 빈 `items`를 반환한다
- [ ] Given 잘못된 `bbox`(누락, 숫자 아님, 4개 아님, 범위 이탈, `min >= max`) When 조회하면 Then `400 PLACE_INVALID_BBOX`
- [ ] Given `limit=0`, `limit=201`, `limit=abc` When 조회하면 Then `400 PLACE_INVALID_LIMIT`
- [ ] Given 없는 category 코드 When 조회하면 Then `400 PLACE_INVALID_CATEGORY`
- [ ] Given 인증 헤더 없이 요청해도 Then 정상 응답한다
- [ ] Given 성공과 모든 오류 응답 Then 본문 `code`가 HTTP 상태코드와 같다
- [ ] Given 예상하지 못한 예외 When 요청하면 Then `500 PLACE_INTERNAL_ERROR`이고 응답에 내부 정보(스택트레이스 등)가 없다
- [ ] Given 없는 경로나 허용되지 않는 메서드 When 요청하면 Then 404/405가 공통 형식으로 응답된다
- [ ] Given `X-Request-Id` 헤더 When 요청하면 Then 응답 헤더에 같은 값이 있다 (없으면 생성)

## 구현 범위 (헥사고날)
| 계층 | 구성 |
|---|---|
| domain | `BoundingBox`(검증 포함 값 객체), `Place` 조회 결과 모델 |
| application | port in `SearchPlacesUseCase`, port out `PlaceQueryPort`, `SearchPlacesService` |
| adapter in | `PlaceController` (DTO 변환, 오류 응답 매핑) |
| adapter out | `PlacePersistenceAdapter` (PostGIS 조회) |
| 마이그레이션 | Flyway `V1`: `category`(시드 포함), `restaurant`, `restaurant_stat`, `restaurant.geom` GiST 인덱스 (`review`는 리뷰 기능 스펙에서 추가) |

테스트 순서: `BoundingBox` 단위 테스트 → `SearchPlacesService`(port out fake) → 컨트롤러 슬라이스 → Testcontainers(PostGIS) 통합 테스트. 통합 테스트는 위 인수 조건을 모두 커버하는 소량 fixture(영업 중/폐업, 업종 다양, bbox 안팎, 동률 포함)를 테스트 SQL로 넣는다.

## 비범위
- 줌/타일 기반 조회 (`GET /api/v1/places/tiles/{z}/{x}/{y}`, 6일차에 캐시와 함께 추가)
- 개인화 정렬 (4일차, recommend 연동)
- 페이지네이션, 거리순 정렬, 이름 검색
- 대량 데이터 적재와 인덱스 전/후 응답 시간 측정 (적재 스펙 이후)
- 리뷰 등록과 `restaurant_stat` 갱신

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 경로 `/api/v1/places` | 게이트웨이 라우팅과 하위 호환 관리 | 버전 없는 경로 |
| 이번 스펙에서 `zoom` 제외 | 줌은 프론트 관심사. `limit`만으로 충분하고 쓰이지 않는 인자를 피함 | `zoom` 쿼리 파라미터 |
| 줌/캐시는 6일차에 `/tiles/{z}/{x}/{y}` | URL이 곧 캐시 키가 되고 지도 타일 방식과 일치 | bbox를 서버가 타일에 맞춰 보정 |
| 정렬은 `reviewCount desc, id asc` | 동률에서도 결과가 결정적이어야 테스트와 캐시가 안정적 | 리뷰 수만 정렬 (비결정적) |
| 읽기 조회는 native SQL(`JdbcClient`) 제안 | `ST_MakeEnvelope`와 GiST 연산자(`&&`)를 그대로 쓰고 `hibernate-spatial` 의존성을 피함. 구현 시 확정 | `hibernate-spatial` + JPA |
