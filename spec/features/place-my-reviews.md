# 내 리뷰 목록

> 2026-12-25: 일기로 바뀜. 현재 기준은 spec/features/place-visit-diary.md

- 서비스: place (API), front (iOS)
- 상태: **승인** (2026-12-18 사용자, 승인 항목 3)

## 동작
- `내 정보` 화면(로그인 상태)에 `내가 남긴 리뷰 N` 줄을 둔다. 누르면 목록 화면이 열린다.
- 목록은 최근에 쓴 순서다. 카드마다 가게 이름, 업종, 내 별점(별 5개 중 몇 개)과 별 캡션(예: `또 가고 싶어요`), 고른 선택 버튼, 쓴 날짜(`2026.12.18`)를 보여 준다.
- 카드를 누르면 그 가게 상세가 열린다.
- 리뷰가 없으면 `아직 남긴 리뷰가 없어요`와 `지도에서 찾아보기` 버튼을 보여 준다. 버튼은 지도 탭으로 옮긴다.
- 수정과 삭제는 이번 범위가 아니다.
- 디자인은 [front-map-home-redesign.md](front-map-home-redesign.md)의 카드·색 값을 쓴다.

## API
`GET /api/v1/places/reviews/mine` — 로그인 필수 (`X-User-Id`, 즐겨찾기 목록과 같은 방식). 없으면 즐겨찾기와 같은 401 응답이다.

응답 (공통 응답 형식 `{code, result}`):
```json
{
  "code": 200,
  "result": {
    "items": [
      {
        "reviewId": 12,
        "rating": 4,
        "tags": ["SOLO", "VALUE"],
        "createdAt": "2026-12-18T10:20:30Z",
        "place": { "...": "지금 PlaceResponse와 같은 필드" }
      }
    ]
  }
}
```
- 최근 순 최대 100개다. 페이지 나누기는 하지 않는다.
- `tags`는 그 리뷰에서 고른 선택 버튼 코드다. 없으면 빈 배열이다.
- 문을 닫은 가게(`restaurant.is_active=false`)의 리뷰는 목록에서 뺀다. 상세를 열 수 없기 때문이다 (구현 중 정함, 2026-12-18)
- 인덱스 `idx_review_user_created (user_id, created_at)`가 이미 있다.

## 인수 조건

### place
- [ ] Given 리뷰 3개를 쓴 사용자 When 목록을 부르면 Then 3개가 최근 순이고, 각 항목에 별점·선택 버튼·쓴 시각·가게 정보가 있다
- [ ] Given 다른 사람의 리뷰 When 내 목록을 부르면 Then 나오지 않는다
- [ ] Given 리뷰가 없는 사용자 When 부르면 Then 200과 빈 `items`다
- [ ] Given `X-User-Id`가 없거나 숫자가 아님 When 부르면 Then 즐겨찾기 목록과 같은 오류다
- [ ] Given 리뷰 101개 When 부르면 Then 최근 100개만 나온다
- [ ] Given 선택 버튼 없이 쓴 리뷰 When 부르면 Then `tags`가 빈 배열이다

### front
- [ ] Core: 응답을 해석해 카드 값(별 캡션, 선택 버튼 이름, 날짜 `yyyy.MM.dd`, 한국 시간 기준)을 만든다
- [ ] Core: 빈 목록이면 빈 상태 문구다. 실패하면 `불러오지 못했어요`와 다시 시도다
- [ ] 앱: 로그인 상태의 `내 정보`에 `myinfo.reviews` 줄이 있고 누르면 `reviews.list`가 열린다. 비로그인이면 줄이 없다
- [ ] 앱: 카드를 누르면 그 가게 상세가 열린다
