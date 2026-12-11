# 리뷰 선택 버튼 (place + front)

상태: 승인 (2026-12-11). 선행: [front-map-dots.md](front-map-dots.md) 병합

## 목적
음식점을 고를 때 도움이 되는 정보를 한 번 눌러 남긴다. 공공데이터에는 없는 정보다. **별점은 음식, 버튼은 그 밖의 것**으로 나눈다.

## 버튼
| 코드 | 이름 |
|---|---|
| `SOLO` | 혼밥하기 좋아요 |
| `GROUP` | 여럿이 가기 좋아요 |
| `VALUE` | 가성비 좋아요 |
| `WAITING` | 웨이팅 있어요 |
| `CLEAN` | 매장이 깨끗해요 |

## 동작
- **리뷰 쓰기(front)**: 별점 아래에 `해당하는 것만 골라 주세요 (선택)`와 버튼 5개. 0~5개를 고르고 다시 누르면 풀린다. 처음에는 아무것도 골라져 있지 않다
- **가게 상세(front)**: `혼밥하기 좋아요 8명`처럼 많은 순으로 보여 준다(제목 `방문자들이 고른 것`). 0명인 버튼은 숨기고, 전부 0명이거나 불러오지 못하면 영역을 그리지 않는다
- **저장(place)**: `POST /api/v1/places/{id}/reviews`에 선택 항목 `tags: ["SOLO"]`를 더한다. 없으면 빈 목록이다. 모르는 코드는 `400 PLACE_INVALID_REVIEW`, 중복은 하나로 친다. 리뷰와 한 트랜잭션으로 저장한다
- **조회(place)**: `GET /api/v1/places/{id}/review-tags` (로그인 불필요) → `result`가 `{"items":[{"tag":"SOLO","count":8}]}`(공통 래퍼 `{code, result}`, [api.md](../convention/api.md)). 많은 순, 0은 뺀다. 가게가 없거나 폐업이면 `404 PLACE_RESTAURANT_NOT_FOUND`
- **DB**: Flyway V7 `review_tag(review_id → review ON DELETE CASCADE, tag varchar(20), PK(review_id, tag))`

## 하지 않는 것
- 추천 점수와 리뷰 이벤트에 쓰지 않는다
- 나중에 기록이 모이면 **지도 위 필터**(예: `혼밥`)로 먼저 쓴다. 혼밥은 그때그때 달라지는 상황이라 고정 성향으로 두지 않는다. 별도 스펙으로 정한다
- 리뷰 수정(지금도 없음)

## 인수 조건
- [ ] Given 버튼 2개를 고르고 등록 Then 상세에 각 1명으로 보인다
- [ ] Given 버튼을 고르지 않음, 또는 `tags` 없는 예전 요청 Then 그대로 등록된다
- [ ] Given 모르는 코드 Then 400이고 리뷰도 저장되지 않는다. 같은 코드 두 번이면 하나만 저장된다
- [ ] Given 여러 명의 리뷰 Then 많은 순으로 나오고 0명은 없다
- [ ] Given 버튼 유무만 다른 리뷰 Then 추천 결과가 같다
