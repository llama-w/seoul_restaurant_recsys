# 맛집 일기 기본 (리뷰를 일기로)

- 서비스: place, recommend, contracts. 앱 화면은 다음 스펙(내 기행 지도, 일기 화면)에서 바꾼다
- 상태: **승인됨** (2026-12-25. 404 처리, 날짜 범위, 하위 호환 미유지, PR #87 먼저 병합까지 함께 승인)
- 사용자 결정 (2026-12-25): 앱 컨셉을 "맛집 기행"으로 바꾼다. 리뷰를 맛집 일기로 바꾼다. 일기는 기본 비공개이고, 원하는 것만 공개한다. 공개 일기가 가게 리뷰를 대신한다
- **2026-12-25 변경 (사용자 결정):** 일기는 항상 비공개다. `visibility`, 가게 공개 일기 API, 공개 관련 인수 조건은 [front-visit-diary.md](front-visit-diary.md)의 「공개 일기 없애기」로 바뀐다
- 나누기: **1 일기 기본(이 문서)** → 2 내 기행 지도와 화면 개편(front) → 3 사진, 카메라, 사진 위치로 가게 찾기(배포와 위치정보법 확인 뒤) → 4 1년 모아보기
- 선행: PR #87(가게 메뉴, Flyway V11)을 먼저 병합한다. 이 문서의 마이그레이션은 V12다

## 외부에 보이는 변경 목록
아직 운영 서버와 실제 사용자가 없다. 그래서 하위 호환을 지키지 않고 바꾼다.

| 종류 | 이름 | 변경 |
|---|---|---|
| 엔드포인트 | `POST /api/v1/places/{id}/reviews` | 본문에 `visitedOn`, `visibility`를 더한다. 같은 가게에 다시 써도 201이다 |
| 엔드포인트 | `PATCH /api/v1/places/reviews/{reviewId}` | 새로 만든다. 내 일기를 고친다 |
| 엔드포인트 | `DELETE /api/v1/places/reviews/{reviewId}` | 새로 만든다. 내 일기를 지운다 |
| 엔드포인트 | `GET /api/v1/places/reviews/mine` | 간 날짜 최근순, 커서로 나눠 받는다. 항목에 `visitedOn`, `visibility`를 더한다 |
| 엔드포인트 | `GET /api/v1/places/{id}/reviews` | 새로 만든다. 그 가게의 공개 일기. 로그인은 필요 없다 |
| 상태코드 | `409 PLACE_REVIEW_DUPLICATE` | 없앤다 |
| 에러코드 | `404 PLACE_REVIEW_NOT_FOUND` | 새로 만든다. 없는 일기, 남의 일기 |
| 필드 | 가게 요약·상세의 `reviewCount` | 뜻이 "리뷰 수"에서 "다녀간 사람 수"로 바뀐다. 이름은 그대로다 |
| 필드 | 가게 요약·상세의 `ratingAvg` | 사람마다 가장 최근 방문 1개의 별점 평균이 된다 |
| 이벤트 | `place.review-created` | 없앤다 |
| 이벤트 | `place.visit-rating-changed` | 새로 만든다. 계약은 `contracts/events/place.visit-rating-changed.json` |

## 목적
맛집에 다녀온 날을 일기처럼 남긴다. 기록은 기본으로 나만 본다. 별점은 이름 없이 가게 평균과 취향 추천에 들어간다. 그래서 공개 일기가 적은 초기에도 평균과 추천이 쌓인다.

## 용어
- **일기**: 가게 1곳에 다녀온 1번의 기록이다. 저장소에서는 지금의 `review` 행이다. 화면에서만 "일기"라고 부른다
- **반영 별점**: 한 사람이 한 가게에 남긴 일기 중 가장 최근 방문의 별점이다. 가장 최근은 `visited_on`이 가장 늦은 것이고, 같으면 `id`가 큰 것이다
- **다녀간 사람 수**: 그 가게에 일기가 1편 이상 있는 사람의 수다

## 데이터 (place, Flyway `V12__visit_diary.sql`)
- `review`에 두 열을 더한다
  - `visited_on date NOT NULL`. 기존 행은 `created_at`의 한국 날짜로 채운다
  - `visibility varchar(10) NOT NULL DEFAULT 'PRIVATE'`, `CHECK (visibility IN ('PRIVATE','PUBLIC'))`. 기존 행은 `PUBLIC`으로 채운다. 지금까지 리뷰는 남에게 보이는 글로 썼기 때문이다
- `uq_review_user_restaurant`를 없앤다
- 인덱스
  - `(user_id, restaurant_id, visited_on DESC, id DESC)`: 반영 별점 찾기
  - `(user_id, visited_on DESC, id DESC)`: 내 일기 목록. 기존 `idx_review_user_created`는 없앤다
  - `(restaurant_id, visited_on DESC, id DESC) WHERE visibility = 'PUBLIC'`: 가게 공개 일기
- `content`(한 줄 평가, 0~1000자)와 `review_tag`는 지금 규칙 그대로 쓴다

## 집계
- `restaurant_stat`은 일기를 쓰고, 고치고, 지울 때마다 그 가게를 다시 집계한다. 지금처럼 음식점 행을 잠그고 SQL 한 문장으로 upsert한다
  - `review_count` = 다녀간 사람 수
  - `rating_avg` = 다녀간 사람마다 반영 별점 1개씩의 평균, 소수 둘째 자리. 일기가 없으면 `NULL`
- 비공개 일기도 집계에 들어간다. 이름과 내용은 나가지 않는다
- 선택 태그 집계(`GET /{id}/review-tags`)는 사람마다 가장 최근 방문 일기의 태그만 센다
- 먹 등급은 일기를 쓴 **가게 수**로 센다. 기준(0, 1, 3, 10, 30)은 그대로다. 등급을 세는 곳(내 리뷰 수, 공개 프로필)을 모두 같은 값으로 바꾼다

## API
### 쓰기 `POST /api/v1/places/{id}/reviews`
- 본문: `{"rating": 5, "content": "웨이팅 30분, 국물 진함", "tags": ["SOLO"], "visitedOn": "2026-12-24", "visibility": "PRIVATE"}`
- `visitedOn`: 선택. 없으면 오늘(Asia/Seoul)이다. 형식은 `YYYY-MM-DD`다. 오늘보다 뒤이거나 2000-01-01보다 앞이면 `400 PLACE_INVALID_REVIEW`
- `visibility`: 선택. 없으면 `PRIVATE`. 다른 값이면 `400 PLACE_INVALID_REVIEW`
- 나머지 입력 규칙, 401, 404는 `place-review-create.md`와 같다
- 같은 가게에 일기가 있어도 새 일기를 만든다
- 응답 `201`은 지금 필드에 `visitedOn`, `visibility`를 더한다

### 고치기 `PATCH /api/v1/places/reviews/{reviewId}`
- 로그인 필수. 본문은 쓰기와 같은 필드이고 모두 선택이다. 보낸 필드만 바꾼다. `content`에 `null`이나 빈 문자열을 보내면 지운다. `tags`를 보내면 그 목록으로 바꾼다
- 없는 일기와 남의 일기는 모두 `404 PLACE_REVIEW_NOT_FOUND`다. 남의 일기가 있는지 알려 주지 않는다
- 응답 `200`은 고친 일기 전체다

### 지우기 `DELETE /api/v1/places/reviews/{reviewId}`
- 로그인 필수. 응답 `200 {"code":200,"result":{"id":17,"deleted":true}}`
- 없는 일기와 남의 일기는 `404 PLACE_REVIEW_NOT_FOUND`다. 지운 일기를 다시 지워도 404다

### 내 일기 `GET /api/v1/places/reviews/mine?cursor=`
- 20편씩, `visited_on DESC, id DESC` 순이다. 응답은 `{"items":[...],"nextCursor":"..."}`이고, 마지막 쪽이면 `nextCursor`가 `null`이다
- 항목: `id`, 가게 요약(지금과 같음), `rating`, `content`, `tags`, `visitedOn`, `visibility`, `createdAt`
- 폐업한 가게의 일기도 나온다. 내 기록이기 때문이다

### 가게 공개 일기 `GET /api/v1/places/{id}/reviews?cursor=`
- 로그인 선택. 그 가게의 `PUBLIC` 일기만 20편씩, `visited_on DESC, id DESC` 순이다
- 항목: `id`, `author`(`userId`, `nickname`), `rating`, `content`, `tags`, `visitedOn`, `mine`(로그인한 본인 일기면 `true`)
- 닉네임은 공개 리스트와 같은 방법으로 받는다. auth 내부 API를 부르고, 실패하면 `맛집러`로 보인다
- 가게가 없거나 폐업이면 `404 PLACE_RESTAURANT_NOT_FOUND`

## 추천 이벤트 `place.visit-rating-changed`
- 발행 조건: 쓰기, 고치기, 지우기 뒤에 그 사람·가게의 반영 별점이 바뀌면 커밋 뒤에 한 번 발행한다. 공개 여부, 내용, 태그만 바뀌면 발행하지 않는다
- 필드: `eventId`(UUID), `occurredAt`, `userId`, `restaurantId`, `rating`(1~5 또는 `null`), `requestId`(선택). `null`은 그 가게의 일기가 모두 지워졌다는 뜻이다
- 전달은 지금처럼 Redis 스트림이다. 스트림 이름은 `place.visit-rating-changed`다. 발행 실패는 지금처럼 WARN 로그를 남기고 요청은 성공으로 답한다
- 일기 본문은 싣지 않는다

## recommend
- worker는 새 스트림을 소비한다. 이벤트마다 `interaction`에 `event_type = REVIEW`, `rating`(NULL 포함), `occurred_at` 행을 하나 저장한다. `event_id`로 중복을 막는 것은 지금과 같다
- 학습과 fold-in은 사람·가게 쌍마다 **가장 늦은 REVIEW 행 하나**만 쓴다. 그 행의 `rating`이 `NULL`이면 그 쌍에 REVIEW가 없는 것으로 본다. 늦음의 기준은 `occurred_at`, 같으면 `id`다
- fold-in: `rating`이 `NULL`이어도 그 유저의 벡터를 다시 계산한다. 남은 REVIEW가 0개면 지금의 첫 리뷰 전 상태(인기순)로 돌아간다
- 탈퇴 처리(`auth-account-deletion.md`)는 그대로 둔다. 새 스트림의 이벤트도 탈퇴한 유저면 저장하지 않는다

## 비범위
- 앱 화면 (다음 스펙)
- 사진, 먹은 메뉴, 카메라, 사진 위치 (`place-review-photos.md`를 일기 기준으로 고친 뒤 3단계)
- 1년 모아보기, 공개 일기 좋아요·댓글, 공개 일기 신고
- `맛집 리스트` 탭 A안 (일기 기본 뒤에 다시 본다)

## 인수 조건
### place: 쓰기
- [ ] Given 로그인한 유저 When `visitedOn`, `visibility` 없이 일기를 쓰면 Then 201이고 `visitedOn`은 오늘(Asia/Seoul), `visibility`는 `PRIVATE`다
- [ ] Given 같은 가게에 일기 1편 When 일기를 또 쓰면 Then 201이고 그 가게에 일기가 2편이다
- [ ] Given `visitedOn`이 내일, `1999-12-31`, `2026-13-01`, 또는 `visibility`가 `FRIENDS` When 쓰면 Then `400 PLACE_INVALID_REVIEW`이고 행이 생기지 않는다
- [ ] Given 기존 리뷰 행 When V12를 적용하면 Then `visited_on`은 `created_at`의 한국 날짜, `visibility`는 `PUBLIC`이다

### place: 고치기, 지우기
- [ ] Given 내 일기 When `rating`만 보내 고치면 Then 200이고 다른 필드는 그대로다
- [ ] Given 내 일기 When `content: null`과 `tags: []`를 보내면 Then 내용과 태그가 지워진다
- [ ] Given 남의 일기, 없는 일기 When 고치거나 지우면 Then 모두 `404 PLACE_REVIEW_NOT_FOUND`이고 행이 그대로다
- [ ] Given 로그인 없음 When 고치거나 지우면 Then `401 PLACE_AUTH_REQUIRED`
- [ ] Given 내 일기 When 지우고 다시 지우면 Then 처음은 200, 다음은 404다

### place: 집계
- [ ] Given A가 한 가게에 12-01 별점 2, 12-20 별점 5를 쓰고 B가 별점 3을 씀 When 가게를 보면 Then `reviewCount`는 2, `ratingAvg`는 4.00이다
- [ ] Given 위 상태 When A가 12-20 일기를 지우면 Then `ratingAvg`는 2.50이고, A가 12-01 일기도 지우면 `reviewCount`는 1이다
- [ ] Given A의 같은 날 일기 2편 When 반영 별점을 고르면 Then 나중에 쓴 것(`id`가 큰 것)이다
- [ ] Given A가 12-20 일기의 `visitedOn`을 11-01로 고침 When 가게를 보면 Then 반영 별점이 12-01 일기의 별점이다
- [ ] Given 비공개 일기만 있는 가게 When 가게를 보면 Then `reviewCount`와 `ratingAvg`에 들어가 있고 공개 일기 목록은 비어 있다
- [ ] Given A의 같은 가게 일기 3편과 다른 가게 일기 1편 When 먹 등급을 세면 Then 2곳이다
- [ ] Given A의 옛 일기 태그 `SOLO`, 최근 일기 태그 `DATE` When 태그 집계를 보면 Then A는 `DATE`만 센다
- [ ] Given 같은 가게에 동시에 일기 쓰기와 지우기 When 둘 다 끝나면 Then `restaurant_stat`이 `review`에서 다시 센 값과 같다

### place: 목록
- [ ] Given 내 일기 25편 When 첫 쪽과 다음 쪽을 부르면 Then 20편과 5편이고 `visited_on DESC, id DESC` 순이며 겹치거나 빠지지 않는다
- [ ] Given 폐업한 가게의 내 일기 When 내 일기를 보면 Then 나온다
- [ ] Given 공개 2편, 비공개 1편인 가게 When 로그인 없이 공개 일기를 보면 Then 200이고 2편이며 비공개는 없다
- [ ] Given 공개 일기의 주인이 로그인 When 공개 일기를 보면 Then 그 항목만 `mine`이 `true`다
- [ ] Given auth 내부 API가 실패 When 공개 일기를 보면 Then 200이고 닉네임이 `맛집러`다
- [ ] Given 없는 가게, 폐업한 가게 When 공개 일기를 보면 Then `404 PLACE_RESTAURANT_NOT_FOUND`

### place: 이벤트
- [ ] Given 첫 일기 When 쓰면 Then 반영 별점으로 이벤트 1건이 나가고, 예시와 실제 메시지가 계약 스키마를 통과한다
- [ ] Given 반영 별점과 같은 별점으로 더 옛날 날짜의 일기를 씀 When 쓰면 Then 이벤트가 나가지 않는다
- [ ] Given 내용, 태그, 공개 여부만 고침 When 고치면 Then 이벤트가 나가지 않는다
- [ ] Given 그 가게의 마지막 일기 When 지우면 Then `rating: null` 이벤트가 나간다
- [ ] Given Redis가 멈춤 When 일기를 쓰면 Then 201이고 WARN 로그가 남는다

### recommend
- [ ] Given 같은 쌍에 rating 5, 2 이벤트가 순서대로 옴 When 학습 행렬을 만들면 Then 그 쌍은 rating 2 하나로 계산된다
- [ ] Given 같은 쌍의 마지막 이벤트가 `rating: null` When 학습 행렬을 만들면 Then 그 쌍에 REVIEW가 없다
- [ ] Given REVIEW가 하나뿐인 유저의 `rating: null` 이벤트 When worker가 처리하면 Then 유저 벡터가 지워지고 rank가 인기순으로 돌아간다
- [ ] Given 같은 이벤트 2번 When 처리하면 Then 행은 1개다
- [ ] Given 탈퇴한 유저의 이벤트 When 처리하면 Then 행도 벡터도 생기지 않는다

### 계약
- [ ] `contracts/events/place.visit-rating-changed.json`의 예시가 스키마를 통과하고, 발행자와 소비자의 테스트가 이 파일을 쓴다
- [ ] `contracts/events/place.review-created.json`과 그 스트림을 쓰는 코드가 남아 있지 않다

## 결정 사항
| 항목 | 추천 (채택) | 버린 대안 |
|---|---|---|
| 일기 공개 기본값 | 비공개, 원하면 공개 (사용자 결정) | 공개 기본, 공개만 있음 |
| 비공개 일기의 별점 | 늘 이름 없이 평균과 추천에 반영 (사용자 결정) | 공개 일기만 반영, 추천에만 반영 |
| 여러 번 방문한 가게의 별점 | 사람마다 최근 방문 1개 (사용자 결정) | 방문마다 모두 셈, 사람마다 평균 |
| 테이블과 API 이름 | `review`를 유지하고 화면에서만 "일기" | `diary`로 바꿈. 바뀌는 범위만 커진다 |
| 먹 등급 기준 | 일기를 쓴 가게 수 | 일기 수. 같은 가게에 반복해서 써서 등급을 올릴 수 있다 |
| 추천 이벤트 | 반영 별점이 바뀔 때만 발행 | 일기마다 발행. recommend가 "최근 1개" 규칙을 다시 계산해야 한다 |
| 기존 리뷰의 공개 여부 | `PUBLIC` | `PRIVATE`. 남에게 보이는 글로 쓴 리뷰를 숨기면 쓴 사람의 뜻과 다르다 |
| 남의 일기 고치기·지우기 | 404 | 403. 그 일기가 있다는 것을 알려 준다 |
| 하위 호환 | 지키지 않음. 운영 서버와 사용자가 없다 | 옛 이벤트와 409를 함께 유지 |
