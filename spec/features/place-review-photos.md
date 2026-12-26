# 리뷰 사진과 먹은 메뉴 (place + front)

- 서비스: place, front, infra (저장소), contracts
- 상태: **초안** (2026-12-24, 승인 필요)
- 선행: [place-menus.md](place-menus.md), 운영 배포 ([infra-deploy-vm.md](infra-deploy-vm.md))

## 목적
공개 자료로 채울 수 있는 가게는 메뉴 약 9%, 사진 약 1%다. 나머지는 다녀온 사람이 남긴 사진과 메뉴로 채운다.

## 동작
### 리뷰 쓰기
- 별점, 선택 버튼 아래에 두 가지를 더한다. 둘 다 선택이다
  - `먹은 메뉴`: 최대 5개. 가게 메뉴가 있으면 눌러서 고르고, 없으면 직접 쓴다(1~40자)
  - `사진`: 최대 3장. 사진첩에서 고른다
- 사진 아래에 `다른 사람에게 보여요. 얼굴이나 개인정보가 나오지 않게 해 주세요`
- 앱은 긴 변 1,600px JPEG로 줄여서 보낸다. 사진 올리기가 실패하면 그 사진만 `다시 시도`를 보여 주고, 사진 없이도 등록할 수 있다

### 사진 올리기 (place)
1. `POST /api/v1/places/review-photos` (로그인 필수, 한 장씩) → `photoId`
2. `POST /api/v1/places/{id}/reviews`에 `photoIds`, `menus`를 더한다. 없으면 지금과 같다
- JPEG, PNG만 받는다. 파일 내용으로 확인한다. 한 장 3MB, 긴 변 4,000px까지
- 서버가 다시 JPEG로 만들어 저장한다. **촬영 위치 같은 부가 정보를 지우기 위해서다**. 보기용 1,600px와 작은 사진 400px 두 개를 만든다
- 서버 메모리가 2GB라 변환은 동시에 2장까지만 한다. 밀리면 `503`과 `Retry-After`
- 한 사람이 하루 30장까지. 리뷰에 붙지 않은 사진은 24시간 뒤 지운다
- 저장은 `PhotoStoragePort` 뒤에 둔다. 개발은 로컬 폴더, 운영은 버킷. 파일 이름은 추측할 수 없는 값으로 한다
- 추천 점수와 리뷰 이벤트에는 쓰지 않는다

### 보여 주기
- 상세 응답의 `photos`에 리뷰 사진을 최신순 최대 20장 더한다. 리뷰 사진이 먼저, TourAPI 사진이 뒤다. 글쓴이 닉네임과 리뷰 본문은 싣지 않는다
- 사진마다 `isMine`과 신고할 때 쓸 `photoId`가 있다
- 방문자가 적은 메뉴는 `visitorMenus`로 따로 준다: `[{ "name": "통영굴밥", "count": 3 }]`. 많은 순 최대 20개. 앱 제목은 `방문자가 먹은 메뉴`
- 방문자 메뉴가 있는 가게도 추천에서 `메뉴 있는 가게`로 본다

### 신고, 차단, 삭제
사진은 다른 사람에게 보이는 글과 같다. App Store [심사 지침 1.2](https://developer.apple.com/app-store/review/guidelines/)는 거르기, 신고와 빠른 대응, 이용자 차단, 연락처를 요구한다.
- **신고:** `POST /api/v1/places/review-photos/{photoId}/report`. **1건이면 바로 숨기고** 운영자가 확인해 되살리거나 지운다. 운영자에게 이메일로 알린다
- **방문자 메뉴 신고:** 같은 가게의 같은 이름을 신고하면 숨긴다
- **차단:** 사진의 `이 사람 사진 보지 않기`. 나에게만 안 보인다
- **거르기:** 직접 쓴 메뉴 이름은 금지어, URL, 전화번호를 막는다. 사진 자동 판별은 넣지 않는다
- **내 사진 지우기:** `DELETE /api/v1/places/review-photos/{photoId}`. 파일도 지운다
- **이용 정지:** 운영자가 사용자의 사진 올리기를 막을 수 있다 (SQL 한 줄과 절차 문서. 관리 화면은 만들지 않는다)
- **탈퇴:** 리뷰와 함께 사진 행과 파일을 지운다. 파일 삭제가 실패하면 다시 시도할 수 있게 지울 목록을 남긴다. 회원 탈퇴 스펙에도 이 항목을 더한다

## API 오류
| 상태 | errorCode | 조건 |
|---|---|---|
| 400 | `PLACE_INVALID_PHOTO` | 형식, 크기, 열 수 없는 사진 |
| 400 | `PLACE_INVALID_REVIEW` | 남의 사진, 이미 쓴 사진, 4장 이상, 메뉴 규칙 위반 |
| 401 | `PLACE_AUTH_REQUIRED` | 비로그인으로 올리기, 신고, 삭제, 차단 |
| 404 | `PLACE_PHOTO_NOT_FOUND` | 없거나 숨긴 사진. 남의 사진을 지우려 할 때도 같다 |
| 429 | `PLACE_PHOTO_LIMIT` | 하루 30장 초과 |
| 503 | `PLACE_PHOTO_BUSY` | 변환 대기 초과 |

## 저장소와 비용
- 운영: AWS Lightsail 버킷 [월 US$1 (5GB, 전송 25GB)](https://aws.amazon.com/lightsail/pricing/). 한 장을 두 크기 합쳐 약 0.4MB로 잡으면 약 12,000장이다(추정)
- [infra-deploy-vm.md](infra-deploy-vm.md)는 "사진을 받기 전에는 버킷이 필요 없다"고 정했다. 이 단계에서 버킷을 Terraform에 더한다. 실제 생성은 사용자 확인 뒤에만 한다
- 서버 디스크에 두지 않는다. `pg_dump`와 스냅샷이 사진만큼 커진다

## 데이터 (place, Flyway)
- `review_photo(id, user_id, review_id NULL → review ON DELETE SET NULL, storage_key, status, created_at)`. `status`는 `PENDING`, `VISIBLE`, `HIDDEN`, `DELETING`
- `review_menu(review_id → review ON DELETE CASCADE, name varchar(40), hidden boolean, PK(review_id, name))`
- `review_photo_report(photo_id, user_id, reason, created_at)`, `photo_block(user_id, blocked_user_id, created_at)`. 둘 다 앞의 두 컬럼이 기본 키다

## 인수 조건
### place
- [ ] Given 사진 2장과 메뉴 2개 When 리뷰 등록 Then 상세에 보인다. 둘 다 없는 예전 요청도 그대로 등록된다
- [ ] Given GPS 정보가 든 JPEG When 올림 Then 저장된 두 파일에 부가 정보가 없고, 회전 정보가 있던 사진은 바로 서 있다
- [ ] Given 확장자만 `.jpg`인 텍스트, 3MB 초과, 4,001px Then `400 PLACE_INVALID_PHOTO`이고 저장소에 파일이 없다
- [ ] Given 남이 올린 사진, 이미 다른 리뷰에 쓴 사진 When 등록 Then 400이고 리뷰도 저장되지 않는다
- [ ] Given 24시간이 지난 `PENDING` 사진 When 정리 Then 행과 파일이 사라진다. 리뷰에 붙은 사진은 남는다
- [ ] Given 신고 1건 Then 바로 모두에게 보이지 않는다. 같은 사람이 다시 신고해도 한 건이다
- [ ] Given 내가 차단한 사람의 사진 Then 나에게만 안 보인다
- [ ] Given 내 사진 삭제 Then 상세에서 사라지고 파일이 지워진다. 남의 사진이면 404이고 그대로다
- [ ] Given 저장소가 꺼짐 Then 사진 올리기만 실패하고 사진 없는 리뷰와 상세 조회는 된다
- [ ] Given 동시에 10장 Then 변환은 2장씩이고 place 메모리가 상한을 넘지 않는다
- [ ] Given 두 사람이 `통영굴밥`과 ` 통영굴밥 ` Then `count`는 2다
- [ ] Given 메뉴 이름에 URL이나 전화번호 Then `400 PLACE_INVALID_REVIEW`
- [ ] Given 방문자 메뉴만 있는 가게 Then 추천 동점에서 메뉴 있는 가게로 친다
- [ ] Given 사진 유무만 다른 리뷰 Then 추천 점수와 이벤트가 같다

### front
- [ ] Core: 4장째는 고를 수 없다. 메뉴 6개째도 같다
- [ ] Core: 한 장이 실패하면 그 장만 다시 시도하고, 사진 없이 등록할 수 있다
- [ ] 앱: 남의 사진에는 신고와 차단, 내 사진에는 삭제가 보인다
- [ ] 앱: 비로그인으로 신고하면 로그인으로 간다

## 비범위
- 이미 쓴 리뷰에 사진 더하기(리뷰 수정이 아직 없다), 앱 안에서 바로 찍기, 동영상
- 리뷰 본문 공개, 관리 화면, 사진 자동 판별, 목록의 작은 사진

## 결정 사항 (승인 필요)
| # | 추천 | 이유 | 버린 대안 |
|---|---|---|---|
| 1 | 앱 → place → 저장소로 올린다 | 위치 정보 제거와 파일 확인을 서버가 보장한다 | 앱이 버킷에 직접 올리기(서버 부담은 적지만 확인이 늦다) |
| 2 | 신고 1건이면 바로 숨긴다 | 혼자 운영해서 바로 확인하기 어렵다. 악용되면 3건으로 올린다 | 공개 리스트처럼 3명 |
| 3 | 사진은 리뷰 본문과 닉네임 없이 보여 준다 | 처음 여는 범위를 좁힌다 | 리뷰 전체 공개 |
| 4 | 운영 배포 뒤에 시작한다 | 버킷과 신고 알림이 운영 환경에 있어야 한다 | 메뉴와 함께 바로 시작 |
