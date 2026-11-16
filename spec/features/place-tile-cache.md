# 타일 단위 음식점 조회 + 캐시

- 서비스: place
- 관련 일차: 6일차 (4/4). **6일차 마지막 태스크, 밀리면 7일차 오전** (승인 질문 7번)
- 상태: 승인됨 (2026-11-16)
- 선행: [place-bbox-search.md](place-bbox-search.md) (조회 쿼리, 인기순, 응답 항목), [place-review-create.md](place-review-create.md) (무효화 시점)
- 승인 질문 번호는 [infra-kafka-events.md](infra-kafka-events.md#승인-질문-6일차-스펙-4개-공통-번호)의 공통 목록

## 목적
지도 타일 좌표(`z/x/y`)로 그 타일 안의 영업 중 음식점을 인기순으로 돌려주고, 결과를 Redis에 캐시한다. bbox는 지도 이동마다 달라 캐시가 맞지 않지만 타일은 URL이 곧 캐시 키다 (기획서 §6). 7일차 부하 테스트와 대시보드의 "캐시 적용 전/후 응답 시간, 적중률" 수치의 대상이다.

## 동작
### 입력
`GET /api/v1/places/tiles/{z}/{x}/{y}` (인증 불필요, 개인화 없음)

| 입력 | 규칙 |
|---|---|
| `z` | 정수 13~18 |
| `x`, `y` | 정수 `0 ≤ x, y < 2^z` |
| 위반, 정수 아님 | `400 PLACE_INVALID_TILE` |

- 좌표 체계: 웹 메르카토르 슬리피맵(XYZ, 원점 좌상단). 지도 라이브러리(Leaflet/OpenLayers/VWorld)의 기본 타일 번호와 같다
- z 하한 13(서울에서 타일 한 변 약 3.9km): 그보다 넓은 화면은 타일 수가 많고 타일당 후보가 수천 개라 이 API의 대상이 아니다. 줌아웃 전략은 비범위(기획서 "1주일 이후")
- `category`, `limit` 파라미터는 없다: 같은 타일 = 같은 URL = 같은 캐시 키로 유지

### 흐름
1. 검증 후 타일 → bbox 변환 (순수 함수 `Tile.toBoundingBox()`):
   `lng = x / 2^z × 360 − 180`, `lat = atan(sinh(π × (1 − 2y / 2^z)))`의 도 단위. 서쪽·북쪽 경계는 `(x, y)`, 동쪽·남쪽은 `(x+1, y+1)`
2. 캐시 조회: Redis `GET place:tile:v1:{z}:{x}:{y}`
   - 있으면 역직렬화해 응답, 응답 헤더 `X-Cache: HIT`
   - 없으면 기존 `PlaceQueryPort.findActiveInBbox(bbox, null, 100)`(인기순 상위 100)로 조회 → `SET ... EX 600` → 응답, `X-Cache: MISS`
   - 결과가 빈 타일도 캐시한다 (빈 바다·산 타일 반복 조회 방지)
3. Redis 오류(연결 실패, 타임아웃 200ms)면 DB로 조회해 응답하고 `X-Cache: BYPASS`, `WARN` 로그. 캐시 장애가 조회 장애가 되지 않게

응답 `200`:
```json
{ "code": 200, "result": { "z": 16, "x": 55883, "y": 25378, "items": [ { "id": 101, "name": "예시식당", "category": "KOREAN", "lat": 37.5665, "lng": 126.9780, "reviewCount": 120, "ratingAvg": 4.35 } ] } }
```
- `items` 원소는 bbox 조회와 같은 `PlaceResponse`
- 경계선 위 음식점은 이웃 타일 양쪽에 나올 수 있다 (bbox 조회의 "경계 포함" 규칙 재사용). 클라이언트는 `id`로 중복을 제거한다

| 상태 | errorCode | 조건 |
|---|---|---|
| 400 | `PLACE_INVALID_TILE` | z/x/y 규칙 위반 |
| 404/405/500 | 기존 공통 | |

### 캐시 값과 키
- 키 `place:tile:v1:{z}:{x}:{y}` (`v1`은 값 형식 버전. 응답 항목이 바뀌면 `v2`로 올려 옛 값을 자연 만료시킨다)
- 값: `PlaceSummary` 목록의 JSON. TTL 600초
- Redis는 compose의 공용 인스턴스(DB 0)를 쓰고 접두사 `place:`로 recommend의 `rc:` 키와 구분한다

### 무효화 (리뷰 등록 시)
- 리뷰 등록이 커밋된 뒤(이벤트 발행과 같은 시점) 그 음식점 좌표를 포함하는 z 13~18의 타일 6개 키를 `DEL`한다 (순수 함수 `Tile.containing(lng, lat, z)`)
- 이유: 리뷰가 `review_count`/`ratingAvg`와 인기순 위치를 바꾼다. TTL 10분을 기다리지 않고 바로 보이게 한다
- 무효화 실패(Redis 오류)는 `WARN` 로그만 남기고 리뷰 등록은 성공. 최대 TTL만큼 옛 값이 보일 수 있다
- `ReviewWritePort.create`가 음식점 좌표를 함께 반환하도록 리뷰 스펙의 반환 모델에 `lng`, `lat`을 추가한다
- 음식점 적재(`data/`)·폐업 처리 같은 대량 변경은 무효화하지 않는다 (TTL로 수렴, 필요하면 `place:tile:*` 수동 삭제)

### 추천 API와의 관계
- `GET /api/v1/places/recommend?bbox=`는 **바꾸지 않는다**: 계속 bbox로 PostGIS 후보를 조회한다 (승인 질문 8번)
- 기획서 §6 "후보는 공용 캐시, 정렬만 유저별"의 완성형(`/recommend/tiles/{z}/{x}/{y}` 또는 bbox를 덮는 타일들의 캐시 후보 합치기)은 7일차 부하 수치를 보고 판단한다. 이번 타일 캐시의 키·값 형식은 그때 후보 캐시로 재사용할 수 있게 둔다

## 인수 조건
### domain (순수 단위)
- [ ] Given `z=0, x=0, y=0` When bbox로 바꾸면 Then `(-180, -85.0511, 180, 85.0511)` (오차 1e-4)
- [ ] Given 서울시청 좌표 `(126.9780, 37.5665)` When `z=16`에서 포함 타일을 구하면 Then `(55883, 25378)`이고, 그 타일의 bbox가 좌표를 포함한다
- [ ] Given 임의 좌표와 z 13~18 Then `containing(lng, lat, z).toBoundingBox()`가 항상 그 좌표를 포함한다 (여러 표본)
- [ ] Given 인접 타일 `(x, y)`와 `(x+1, y)` Then 앞 타일의 동쪽 경계 = 뒤 타일의 서쪽 경계
- [ ] Given `z=12`, `z=19`, `x=-1`, `x=2^z`, `y=2^z` Then 검증 오류. `z=13, x=0, y=0`과 `z=18, x=2^18−1` 통과
- [ ] Given 좌표 When 무효화 대상 타일을 구하면 Then z 13~18 각각 하나씩 6개

### application (port fake)
- [ ] Given 캐시 미스 Then `PlaceQueryPort.findActiveInBbox(타일 bbox, null, 100)` 1회, 캐시 저장 1회(TTL 600), 결과 `MISS`
- [ ] Given 캐시 적중 Then `PlaceQueryPort` 호출 0회, 결과 `HIT`
- [ ] Given 빈 결과 Then 빈 목록도 저장된다
- [ ] Given 캐시 조회가 예외 Then DB 조회 결과로 응답하고 `BYPASS`, 저장 시도 없음
- [ ] Given 캐시 저장이 예외 Then 조회 결과로 응답하고 `MISS`(예외 없음)
- [ ] Given 리뷰 등록 성공 When 서비스가 끝나면 Then 그 음식점 좌표의 타일 키 6개로 무효화가 1회 호출된다. 무효화가 예외여도 등록 결과는 성공

### adapter in (MockMvc)
- [ ] Given 정상 요청 Then `200`, `code == 200`, `result.z/x/y/items`, 헤더 `X-Cache`
- [ ] Given `z=abc`, `z=12`, `x=-1`, `y=65536`(z=16) Then `400 PLACE_INVALID_TILE`
- [ ] Given 기존 `/api/v1/places`, `/recommend`, `/{id}/reviews` Then 경로 충돌 없이 그대로 동작

### adapter out (Testcontainers Redis + PostGIS)
- [ ] Given 빈 Redis When 같은 타일을 두 번 조회 Then 첫 번째 `MISS`, 두 번째 `HIT`이고 본문이 같다. 키 TTL이 0 < ttl ≤ 600
- [ ] Given 캐시된 타일 안 음식점에 리뷰 등록 When 다시 조회 Then `MISS`이고 그 음식점의 `reviewCount`가 1 늘어 있다
- [ ] Given Redis 컨테이너 정지 When 조회 Then `200`, `X-Cache: BYPASS`, 약 200ms 타임아웃 안에서 DB 결과
- [ ] Given bbox 조회 `GET /api/v1/places?bbox=<타일 bbox>&limit=100` Then 타일 조회와 같은 음식점, 같은 순서

### 종단 (수동)
- [ ] Given compose 기동 When gateway 경유 `GET :9000/api/v1/places/tiles/16/55883/25378` 두 번 Then `MISS` → `HIT`, 두 번째 응답이 빠르다 (시간은 기록만. 수치 비교는 7일차 k6)

## 구현 범위 (헥사고날)
| 계층 | 구성 |
|---|---|
| domain | `Tile`(생성자는 z 0~18, API 범위 13~18 검사는 `Tile.of`; `toBoundingBox`, `containing`, `invalidationTargets`), `TileCacheResult`(`HIT`/`MISS`/`BYPASS`) |
| application | port in `GetTileUseCase`, port out `TileCachePort`(`get`, `put(ttl)`, `evict(keys)`), 서비스 `GetTileService`. `CreateReviewService`에 무효화 호출 추가 |
| adapter in | `TileController`, 응답 DTO, `X-Cache` 헤더 |
| adapter out | `cache/RedisTileCacheAdapter`(Spring Data Redis `StringRedisTemplate`, Jackson 직렬화, 명령 타임아웃 200ms, `connect-timeout` 200ms, Spring Data Redis repositories 끔(JPA 스캔 충돌 방지), D6-T5 추가) |
| config | `PLACE_REDIS_URL`(기본 `redis://localhost:6379/0`), 빈 등록 |
| 의존성 | `spring-boot-starter-data-redis`, 테스트 `testcontainers` Redis(GenericContainer) |

## 비범위
- 추천 API의 타일 후보 캐시 (승인 질문 8번), 개인화 타일
- z 13 미만 줌아웃 집계(격자 상위 후보 사전 집계), 클러스터링
- HTTP 캐시 헤더(`Cache-Control`/`ETag`), CDN·gateway 캐시(`proxy-cache` 플러그인)
- 적중률 지표 수집 (7일차 Prometheus. 지금은 `X-Cache` 헤더로만 확인)
- 대량 변경(적재, 폐업) 시 무효화

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 웹 메르카토르 XYZ | 지도 라이브러리 기본값, 프론트가 타일 번호를 그대로 쓴다 | 자체 격자(위경도 고정 간격, 지도 타일과 불일치), 지오해시 |
| z 13~18 | 서울에서 타일당 후보가 100개 상한과 맞는 범위로 본다. 13 미만은 별도 집계 전략이 필요 | 전 범위(줌아웃 시 타일 하나에 수천 개, 의미 없는 상위 100) |
| 타일당 인기순 상위 100, 파라미터 없음 | URL = 캐시 키. 화면 하나에 타일 4~12개라 화면당 수백 개 | `limit`/`category` 파라미터(키 폭증, 적중률 저하) |
| 캐시 대상 = 공개 음식점 목록 | 개인화 결과는 유저별이라 공용 캐시가 안 된다(기획서 §6). 6일차 범위를 지킨다 | 추천 후보 캐시까지(추천 경로 변경, 범위 증가) |
| TTL 10분 + 리뷰 시 즉시 무효화 | 리뷰가 유일한 런타임 변경 경로라 무효화 대상이 명확하다. TTL은 무효화 실패의 안전망 | TTL만(리뷰가 최대 10분 늦게 보임), 무효화만(실패 시 영구 불일치) |
| Redis 장애 시 우회(BYPASS) | 캐시는 성능용이지 정확성 의존이 아니다 | 503(캐시 장애가 지도 장애) |
| place가 Redis를 직접 쓴다 | 기획서 "Redis: 벡터/캐시", db-design "타일 캐시: Redis". 서비스 4개 상한 안에서 해결 | 별도 캐시 서비스, gateway `proxy-cache`(무효화 제어 어려움) |
| 키 접두사로 recommend와 공유 인스턴스 분리 | 인스턴스 하나로 충분하고 DB 번호보다 키 접두사가 관측·정리에 명확 | Redis DB 1번 사용 |

## 확신이 약한 부분
- z 하한 13과 상위 100이 합성 음식점 5만/실데이터 14만 기준으로 적절한지 측정하지 않았다
- Spring Data Redis(Lettuce)의 명령 타임아웃 200ms 설정이 연결 실패 시에도 200ms 안에 끝나는지(연결 타임아웃은 별도) 구현 시 확인
