# iOS 앱 1단계 (SwiftUI, 지금 API만으로)

- 서비스: front (iOS 클라이언트, `front/`) / 관련 단계: 출시 트랙 R3 앞부분 ([app-store-release-roadmap.md](../plan/app-store-release-roadmap.md))
- 상태: 승인됨 (2026-12-09, 승인 질문 1~9 모두 추천안, Q7은 CI 없음·로컬만)
- 작성: 2026-12-09 (기획자)
- 사용자 결정 (2026-12-09, 이 문서의 전제): Swift 네이티브(SwiftUI), 모노리포 `front/`. 로컬 개발(시뮬레이터 → 개발 맥 gateway `http://localhost:9000`). 서버 배포는 나중. 비용 최소, 포트폴리오용
- 기준 구현: [web-map-page.md](web-map-page.md) (같은 API를 쓰는 웹 지도 페이지, 순수 함수 `web/lib.js`)
- 시안: `docs/design/stitch/` 5화면(map-home, login, place-detail, review-write, my-info)과 `tastile_design_system.md`

> 일부 변경(2026-12-11): [front-map-dots.md](front-map-dots.md)가 우선한다.

## 외부에 보이는 변경 목록
**없음.** 백엔드 API·`contracts/`·응답 필드·상태코드·에러코드를 바꾸지 않는다. 앱은 지금 공개 API 5개만 쓴다:

| 메서드 | 경로 | 용도 |
|---|---|---|
| POST | `/api/v1/auth/signup` | 가입 |
| POST | `/api/v1/auth/login` | 로그인 (액세스 15분, 리프레시 14일) |
| GET | `/api/v1/places/recommend?bbox=&limit=20` | 지도 화면 추천 (토큰 있으면 `Authorization: Bearer`) |
| POST | `/api/v1/places/{id}/reviews` | 리뷰 등록 (`rating` 1~5, `content` 선택 0~1000자) |
| (선택) POST | `/api/v1/auth/refresh` | 승인 질문 Q6을 "갱신함"으로 고를 때만 |

## 목적
웹 지도 페이지와 같은 개인화 추천(지도를 움직이면 화면 안 추천이 바뀜, 리뷰를 쓰면 추천이 바뀜)을 iOS 네이티브 앱으로 보여 준다. 백엔드를 건드리지 않고 지금 API로 닫히는 흐름만 만들고, 시안에 있지만 API가 없는 것은 2단계 백로그로 넘긴다.

## 범위 요약 (화면별)

| 화면 (시안) | 1단계에서 하는 것 | 1단계에서 빼는 것 (→ 2단계) |
|---|---|---|
| 지도 홈 (`map-home`) | 네이버 지도, 화면 bbox 추천 20개 번호 핀, 하단 시트 목록(순위·이름·업종·평점·리뷰 수), 이동 끝 300ms 디바운스 후 재호출·이전 요청 취소, 상단 칩은 서버 `strategy` **표시만**, 핀 ↔ 목록 서로 강조 | 칩으로 전략 직접 전환, 시트 제목의 동네 이름("을지로 · 종로 일대"), 타일 점(아래 결정 6) |
| 로그인 (`login`) | 이메일 로그인·가입, "로그인 없이 지도 둘러보기" | 카카오·Apple·구글 로그인 |
| 식당 상세 (`place-detail`) | 목록에서 넘긴 값만: 이름·업종·평점·리뷰 수·위치 미리보기(작은 지도에 핀 1개)·리뷰 쓰기 버튼 | 주소, 대표 메뉴·사진, 항목별 평점, 이용 정보(화장실·재방문·웨이팅·추천 방문) |
| 리뷰 쓰기 (`review-write`) | 전체 평점(별 1~5) + 선택 본문 | 항목별 평점, 화장실 여부·위생, 재방문 의사, 방문 목적·웨이팅 태그 |
| 내 정보 (`my-info`) | 로그인 상태(이메일 또는 "붙여넣은 토큰"), 로그아웃, 디버그 빌드에서만 "개발자" 영역(개발 토큰 붙여넣기, 마지막 `X-Request-Id` 복사) | 프로필·계정 연동 표시, 리뷰 수, 내 리뷰 목록·수정 |
| 하단 탭 | 지도 / 즐겨찾기([place-bookmarks.md](place-bookmarks.md)) / 내 정보 | — |
| 즐겨찾기 탭 (12-11에 `내 리뷰` 탭을 대체) | 저장한 가게 목록, 비었으면 안내 | 내 리뷰 목록 |

## 동작

### 지도 홈
- 시작 위치 서울시청 (37.5665, 126.9780), 줌 15 (웹과 같음)
- 카메라 이동이 끝나면(`NMFMapViewCameraDelegate.mapViewCameraIdle`) 300ms 디바운스 후 `GET /api/v1/places/recommend?bbox=<보이는 영역>&limit=20`. 디바운스 중 다시 움직이면 타이머를 다시 잰다. 요청 중에 새 이동이 오면 이전 요청 `Task`를 취소하고(취소된 결과는 그리지 않음) 마지막 결과만 그린다
- 보이는 영역: 하단 시트가 지도 아래를 가리므로 지도의 `contentInset.bottom`을 접힌 시트 높이로 두고 `contentBounds`(가려지지 않은 영역)를 bbox로 쓴다. 경계가 비어 있으면(`isUsableBounds` 거짓) 호출하지 않는다 (웹 D8-T1b의 bbox 400 재발 방지)
- 핀: 순위 번호가 적힌 원형 핀 20개 (`warm-orange` 배경, 흰 숫자, `mono-sm`). 핀을 누르면 시트 목록의 그 항목으로 스크롤·강조, 목록 항목을 누르면 그 핀 강조 + 상세 화면으로 이동
- 하단 시트: 접힘(제목 + 1~2개)/펼침 두 단계. 제목 `내 취향 서울 맛집 20`(als) 또는 `인기 서울 맛집 20`(popularity). 항목: 순위 배지, 이름, 업종 한글명, 별 아이콘 + 평점 소수 1자리, `(리뷰 수)` 천 단위 쉼표. `ratingAvg`가 `null`이면 평점 자리에 `리뷰 없음`
- 상단 칩 두 개(`내 취향 추천`, `인기순`): 응답의 `strategy`에 해당하는 칩만 활성으로 **표시**하고 누를 수 없다(비활성 칩을 누르면 아무 일 없음). 서버가 모르는 `strategy` 값을 주면 두 칩 모두 비활성
- 오류: 5xx·연결 실패는 시트 위 배너 "추천을 불러오지 못했어요" + 다시 시도. 직전 결과(핀·목록)는 지우지 않는다
- 네이버 지도 키가 없거나 인증 실패(`NMFAuthManagerDelegate` 401/429/800): 지도 대신 "네이버 지도 키 없음" 안내를 보여 주고, 추천 목록은 서울시청 기준 기본 경계(`boundsAround(center, 15, 화면 폭, 화면 높이)`)로 그대로 동작한다 (웹과 같은 정책. 키 없는 환경에서도 앱 흐름을 확인할 수 있게)

### 로그인·가입·토큰
- 로그인: `POST /api/v1/auth/login` → `accessToken`, `refreshToken`을 **Keychain**에 저장(`kSecClassGenericPassword`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). 앱을 다시 켜도 로그인 상태 유지
- 가입: `POST /api/v1/auth/signup` 201 → 같은 이메일·비밀번호로 바로 로그인. `409 AUTH_EMAIL_TAKEN`, `400 AUTH_INVALID_EMAIL/PASSWORD`는 입력 칸 아래 메시지(서버 `message` 대신 `errorCode`별 고정 한국어 문구)
- 로그인 실패 `401 AUTH_INVALID_CREDENTIALS`는 "이메일 또는 비밀번호가 맞지 않아요" (로그아웃 분기와 구분)
- **토큰 만료**: 아무 요청이 `401 GATEWAY_INVALID_TOKEN`을 받으면 Keychain 토큰을 지우고 로그아웃 상태로 바꾸고, "다시 로그인해 주세요" 배너를 보인다. 지도 추천은 토큰 없이 한 번 다시 불러 화면이 비지 않게 한다(→ `popularity`). 리프레시는 하지 않는다 (결정 Q6). **12일차 [user-onboarding.md](user-onboarding.md) "로그인 자동 유지"로 대체**: 리프레시 토큰이 있으면 `/auth/refresh`를 한 번만(동시 요청이 여럿이어도) 부르고 원래 요청을 다시 보낸다. 갱신이 401이면 위처럼 로그아웃
- 개발 토큰 붙여넣기(디버그 빌드의 내 정보 > 개발자): 합성 유저(`issue_dev_token --sub 1000000`) 토큰을 액세스 토큰으로만 저장(리프레시 없음). 표시 이름 "붙여넣은 토큰". 15분 뒤 만료되면 위 401 분기
- 로그아웃: Keychain 토큰 삭제 → 지도 다시 불러오기. 서버 로그아웃 API는 없다 (R1)

### 식당 상세
- 목록 항목(`PlaceSummary`: `id`, `name`, `category`, `lat`, `lng`, `reviewCount`, `ratingAvg`)을 그대로 넘겨 그린다. 상세 API를 부르지 않는다 (없음)
- 표시: 업종 한글명, 이름, 별점(소수 1자리)·`리뷰 N개`, 위치 미리보기(높이 160pt 작은 네이버 지도, 그 음식점 핀 1개, 조작 끔), `리뷰 쓰기` 버튼
- 비로그인 상태에서 `리뷰 쓰기`를 누르면 로그인 화면으로 보낸다

- **주소 (2026-12-11 추가)**: 실제 음식점 데이터로 바뀌어 주소가 생겼다. place의 목록·추천 응답 항목에 `roadAddress`(문자열 또는 null, 없으면 지번 주소로 대신하지 않음)를 더하고 상세에 표시한다. null이면 주소 줄을 숨긴다. v1 안의 필드 추가라 기존 클라이언트는 그대로 동작한다
- **핀 가림 (2026-12-11 추가)**: 핀이나 목록 항목을 골라 시트가 펼쳐져도, 고른 핀이 시트 위 보이는 영역에 있도록 카메라를 옮긴다. 이 카메라 이동만으로는 추천을 다시 부르지 않는다(고른 항목이 사라지지 않게)

### 리뷰 쓰기
- 별 5개(필수, 기본 선택 없음) + "상세 리뷰 더 쓰기 (선택)" 펼침 본문. 글자 수 표시 `n / 1000` (서버 규칙과 같게 앞뒤 공백 제거 후 유니코드 코드 포인트 수)
- 등록 버튼은 별점을 골라야 활성. 보내기 전 클라이언트 검증은 서버 규칙과 같은 순수 함수(`ReviewDraft.validate`)
- 결과: `201` → 상세를 닫고 지도로 돌아가 "리뷰를 남겼어요" 토스트, 지도 추천을 즉시 다시 부른다(worker fold-in이 비동기라 바로 `als`가 아닐 수 있다. 다음 이동 때 반영) / `409 PLACE_REVIEW_DUPLICATE` → "이미 리뷰를 남긴 곳이에요" / `404 PLACE_RESTAURANT_NOT_FOUND` → "문을 닫았거나 없는 가게예요" / `401 PLACE_AUTH_REQUIRED` → 로그인 화면 / `401 GATEWAY_INVALID_TOKEN` → 토큰 만료 분기 / `400 PLACE_INVALID_REVIEW` → "평점과 내용을 확인해 주세요"

### 내 정보·내 리뷰
- 내 정보: 로그인 상태면 이메일(로그인 때 입력한 값을 Keychain 옆 `UserDefaults`에 표시용으로 저장)과 `로그아웃`, 비로그인이면 `로그인` 버튼
- 즐겨찾기 탭: 최근 저장한 순서. 내 리뷰 목록은 없다

### 계층 (헥사고날을 클라이언트에 맞춰 축소)

```
front/
├── project.yml                       # XcodeGen 정의 (정본). .xcodeproj는 생성물, 커밋 안 함
├── Config/
│   ├── Base.xcconfig                 # 공통 (#include? "Secrets.xcconfig")
│   ├── Debug.xcconfig                # API_BASE_URL = http:/$()/localhost:9000, ATS 로컬 허용 plist
│   ├── Release.xcconfig              # API_BASE_URL = (빈 값, 운영 도메인은 배포 스펙에서)
│   ├── Secrets.example.xcconfig      # NAVER_MAP_CLIENT_ID = (빈 값)  ← 커밋
│   └── Secrets.xcconfig              # 실제 값 ← .gitignore
├── Packages/TastileCore/             # 로컬 SPM 패키지: Foundation만 import (SwiftUI·UIKit·NMapsMap 금지)
│   ├── Sources/TastileCore/
│   │   ├── Geo.swift                 # Bounds, bboxString, isUsableBounds, boundsAround
│   │   ├── API/                      # Envelope 디코딩, PlaceSummary, Strategy, 요청 만들기, classifyError, APIClient(URLSession)
│   │   ├── Domain/                   # CategoryLabel, RatingFormat, ReviewDraft.validate
│   │   ├── Ports.swift               # TastileAPI, TokenStore, Clock 프로토콜
│   │   └── Features/                 # MapModel, SessionModel, ReviewModel (@Observable, 포트에만 의존)
│   └── Tests/TastileCoreTests/       # 인수 조건 "단위" 전부 (fake 포트, URLProtocol 스텁)
├── Tastile/                          # 앱 타깃 (어댑터 + 화면)
│   ├── App/                          # TastileApp, 의존성 조립, 탭
│   ├── Adapters/                     # KeychainTokenStore, NaverMapView(UIViewRepresentable), NaverAuth
│   ├── Screens/                      # Map, Login, PlaceDetail, ReviewWrite, MyInfo, MyReviews
│   ├── Design/                       # DesignTokens.swift (색·타이포·간격·모서리)
│   ├── Info.plist, Info-Debug.plist  # Debug에만 ATS 로컬 허용
│   └── Resources/
├── TastileTests/                     # 시뮬레이터가 필요한 테스트만 (Keychain, 디자인 토큰)
├── scripts/test.sh                   # xcodegen generate → swift test(Core) → xcodebuild test(앱)
└── README.md                         # 준비물, 키 넣는 법, 실행·테스트 명령
```

- `TastileCore`가 웹 `lib.js`의 자리다: 같은 입력에 같은 결과를 내도록 웹 테스트 케이스를 그대로 옮긴다 (bbox 문자열, 경계 검사, 응답 파싱, 오류 분류, `boundsAround`)
- 화면 상태 모델(`MapModel` 등)도 Core에 둔다: `TastileAPI`·`TokenStore`·`Clock` 포트에만 의존하므로 시뮬레이터 없이 디바운스·취소·401 분기를 단위 테스트한다. SwiftUI 뷰는 모델을 그리기만 한다
- 어댑터끼리 직접 부르지 않는다: `NaverMapView`는 카메라 이동을 `MapModel.cameraIdle(bounds:)`로 넘기고, 핀은 `MapModel.items`를 그린다
- `Clock` 포트: 디바운스 테스트를 실제 300ms 대기 없이 돌리기 위해 (`ContinuousClock`/테스트용 수동 시계)

### 프로젝트 구성
| 항목 | 값 |
|---|---|
| 프로젝트 생성 | **XcodeGen** `front/project.yml` → `xcodegen generate`로 `Tastile.xcodeproj` 생성. `.xcodeproj`는 커밋하지 않는다 (결정 Q1) |
| 최소 iOS | **17.0** (`@Observable`, `NavigationStack`, 시트 detent를 바로 쓸 수 있다) (결정 Q2) |
| Swift | Xcode 기본 툴체인. Core는 Swift 6 언어 모드, 앱 타깃은 Swift 5 모드(Objective-C 기반 NMapsMap 타입의 Sendable 경고를 피함) |
| 번들 ID | `com.llamaw.tastile` (안, 결정 Q3). NCP 콘솔의 Maps 애플리케이션에 iOS Bundle ID로 등록해야 지도 인증이 된다 |
| SPM 의존성 | **NMapsMap 하나만**: `https://github.com/navermaps/SPM-NMapsMap` (공식 가이드가 SPM·CocoaPods 둘 다 지원. SPM을 쓴다). 버전은 구현 시 최신 릴리스로 정확히 고정(`exactVersion`). 그 밖의 서드파티(네트워킹·Keychain 래퍼)는 쓰지 않는다 |
| 네이버 키 주입 | `Secrets.xcconfig`(gitignore)의 `NAVER_MAP_CLIENT_ID` → Info.plist `NMFNcpKeyId = $(NAVER_MAP_CLIENT_ID)`. 앱 시작 시 값이 비어 있지 않을 때만 `NMFAuthManager.shared().client = NMFNcpKeyClient(ncpKeyId:)`. 웹의 `.env.example` → `.env.dev`와 같은 원칙: 예시 파일만 커밋하고 사용자가 복사해 채운다. Client Secret은 앱에 넣지 않는다 |
| API 주소 | xcconfig `API_BASE_URL` → Info.plist `TastileAPIBaseURL`. Debug `http://localhost:9000` (xcconfig에서 `//`가 주석이 되므로 `http:/$()/localhost:9000`로 쓴다) |
| ATS | Release Info.plist에는 예외 없음. Debug Info.plist에만 `NSAppTransportSecurity > NSAllowsLocalNetworking = YES` (localhost HTTP만 허용, `NSAllowsArbitraryLoads`는 쓰지 않는다) |
| 시뮬레이터 → 백엔드 | 시뮬레이터의 `localhost`는 개발 맥이라 `docker compose --profile app up`의 gateway 9000에 그대로 붙는다. 실기기는 1단계 범위 밖 |
| 폰트 | 1단계는 **시스템 폰트**(SF / Apple SD Gothic Neo)에 시안의 크기·굵기·행간만 맞춘다. Noto Sans KR·Red Hat Mono 번들은 결정 Q5 |
| 디자인 토큰 | `Design/DesignTokens.swift`: `tastile_design_system.md`의 `colors`(warm-orange, star-amber, light.* 중 쓰는 것), `typography`(display-lg-mobile ~ mono-sm), `spacing`, `rounded`, 시트·칩 그림자(`0 4 16 rgba(38,24,20,0.10)`), 모션(120ms/260ms)을 상수로. 화면 코드에 hex·숫자를 직접 쓰지 않는다 |
| 준비물 (사람, 한 번) | Xcode 설치 후 `sudo xcode-select -s /Applications/Xcode.app` (현재 개발 맥은 CommandLineTools로 잡혀 `xcodebuild`가 동작하지 않음, 2026-12-09 확인), `brew install xcodegen`, NCP 콘솔에 iOS Bundle ID 등록 |
| CI | **없음 — 로컬만** (결정 Q7, 2026-12-09 사용자 최종: "무조건 로컬로만"). 테스트는 개발 맥에서 `front/scripts/test.sh`(Core `swift test` + `xcodebuild test`)로 돌리고, PR 본문에 실행 결과를 붙인다. GitHub Actions에 iOS·Core 잡을 만들지 않는다 |

## API
(2026-12-11) 위 `roadAddress` 추가를 빼면 백엔드 변경 없음. `contracts/` 변경 없음. 앱이 쓰는 요청·응답은 각 스펙이 정본이다: [auth-signup-login.md](auth-signup-login.md), [place-recommend.md](place-recommend.md), [place-bbox-search.md](place-bbox-search.md)(`PlaceSummary` 모양, `ratingAvg` null 가능), [place-review-create.md](place-review-create.md), [gateway-kong.md](gateway-kong.md)(`401 GATEWAY_INVALID_TOKEN`, 502/503/504는 Kong 기본 형식 `{"message"}`).

## 인수 조건

### 단위 — Core (`cd front/Packages/TastileCore && swift test`, 시뮬레이터 불필요. `xcodebuild test`에서도 같이 돈다)
웹 `lib.test.mjs`와 같은 케이스:
- [ ] Given 경계 (서→동 126.97~126.99, 남→북 37.56~37.57) When `bboxString` Then `126.97,37.56,126.99,37.57` (소수 최대 6자리)
- [ ] Given 남==북, 서==동, `NaN`이 섞인 경계 When `isUsableBounds` Then 모두 거짓. 정상 경계는 참
- [ ] Given 서울시청, 줌 15, 390×844pt When `boundsAround` Then 서<동, 남<북이고 중심이 서울시청(오차 1e-6도 이내)
- [ ] Given `{code:200,result:{strategy:"als",items:[3개]}}` When 추천 응답 디코딩 Then 순위 1·2·3이 붙은 목록과 `.als`
- [ ] Given `strategy:"popularity"` Then `.popularity`. Given 모르는 값 `"hybrid"` Then 디코딩 실패가 아니라 `.unknown("hybrid")` (v1 안의 필드·값 추가에 깨지지 않음)
- [ ] Given 항목에 모르는 필드(`"distance": 12`)가 있음 Then 디코딩 성공
- [ ] Given `ratingAvg: null`, `reviewCount: 0` Then 디코딩 성공, 표시 문구 `리뷰 없음`
- [ ] Given `401` + `GATEWAY_INVALID_TOKEN` When `classifyError` Then `.authExpired`
- [ ] Given `401` + `AUTH_INVALID_CREDENTIALS` Then `.client(errorCode: "AUTH_INVALID_CREDENTIALS")` (로그인 실패가 로그아웃 분기로 가지 않음)
- [ ] Given `401` + `PLACE_AUTH_REQUIRED` Then `.loginRequired`
- [ ] Given `502` + Kong 기본 형식 `{"message":"An invalid response was received from the upstream server"}` Then `.upstream`, 메시지 보존
- [ ] Given 본문이 비었거나 JSON이 아님 + `500` Then `.upstream`, 메시지 `HTTP 500` (크래시 없음)
- [ ] Given 업종 코드 11개(`KOREAN`, `CHINESE`, `JAPANESE`, `WESTERN`, `SNACK`, `CHICKEN`, `FASTFOOD`, `CAFE`, `PUB`, `ASIAN`, `ETC`) When `CategoryLabel` Then 한식·중식·일식·양식·분식·치킨·패스트푸드·카페/디저트·주점·아시안·기타. 모르는 코드는 `기타`
- [ ] Given 평점 4.35 / 4.0 / `null` Then `4.4`(반올림 소수 1자리) / `4.0` / `리뷰 없음`. Given 리뷰 수 1284 Then `(1,284)`
- [ ] Given 별점 0, 6, 미선택 When `ReviewDraft.validate` Then 오류. 1, 5 통과
- [ ] Given 본문 `"  맛있어요  "` Then `"맛있어요"`, `"   "`와 `""` Then `nil`, 코드 포인트 1001개 Then 오류, 1000개 통과, 이모지 `👍` 1000개 통과 (서버 규칙과 같음)

요청 만들기·HTTP (URLProtocol 스텁, 네트워크 없음):
- [ ] Given 토큰 없음 When 추천 요청 Then `GET {base}/api/v1/places/recommend?bbox=126.97,37.56,126.99,37.57&limit=20`이고 `Authorization` 헤더가 없다
- [ ] Given 토큰 `t` Then `Authorization: Bearer t`
- [ ] Given 리뷰 `rating 5`, 본문 `nil` When 리뷰 요청 Then `POST {base}/api/v1/places/913/reviews`, 본문 JSON `{"rating":5}` 또는 `{"rating":5,"content":null}`, `Content-Type: application/json`
- [ ] Given 로그인 응답 200 Then `accessToken`·`refreshToken`이 결과에 담긴다. 응답 헤더 `X-Request-Id`는 마지막 요청 id로 보관된다

상태 모델 (fake API·TokenStore·수동 Clock):
- [ ] Given `MapModel` When 100ms 간격으로 `cameraIdle`이 3번 오고 시계를 300ms 진행 Then 추천 호출은 1번, 마지막 경계로
- [ ] Given 첫 요청이 응답 전(fake가 대기) When 새 `cameraIdle` → 300ms Then 첫 요청 Task가 취소되고, 첫 응답이 나중에 와도 `items`는 두 번째 결과다
- [ ] Given 쓸 수 없는 경계 When `cameraIdle` Then 호출 0번
- [ ] Given 토큰이 저장된 상태 When 추천이 `.authExpired` Then `TokenStore`가 비고, 세션이 로그아웃이며, "다시 로그인" 배너 상태가 켜지고, 토큰 없이 추천을 1번 다시 부른다
- [ ] Given 추천이 `.upstream` Then 직전 `items`는 그대로이고 오류 배너 상태가 켜진다
- [ ] Given `SessionModel` When 로그인 성공 Then 액세스·리프레시가 저장되고 상태가 로그인. When 로그아웃 Then 둘 다 지워진다. When 개발 토큰 붙여넣기 Then 액세스만 저장되고 표시 이름 `붙여넣은 토큰`
- [ ] Given 가입 201 Then 같은 자격으로 로그인이 이어서 1번 호출된다. 가입 409 Then 로그인 호출 없음, 문구 `이미 가입된 이메일이에요`
- [ ] Given `ReviewModel` When 201 Then "지도 새로고침" 신호가 1번 나간다. When 409 Then 문구 `이미 리뷰를 남긴 곳이에요`, 신호 없음
- [ ] Given `TastileCore` 소스 When `import` 문을 모으면 Then `Foundation`(+`Observation`) 외에 없다 (SwiftUI·UIKit·NMapsMap 금지. 테스트 또는 `scripts/test.sh`의 grep 검사)

- [ ] (2026-12-11) Given 주소가 있는 음식점과 없는 음식점 When 목록·추천을 부르면 Then 항목에 `roadAddress`가 각각 문자열과 null로 있고, Core는 그 필드가 없는 응답도 디코딩한다
- [ ] (2026-12-11) Given 고른 항목 때문에 카메라가 움직임 When `cameraIdle` Then 추천을 다시 부르지 않는다. 그 뒤 사용자가 지도를 움직이면 다시 부른다

### 단위 — 앱 타깃 (`xcodebuild test -scheme Tastile -destination 'platform=iOS Simulator,name=<설치된 iPhone>'`)
- [ ] Given `KeychainTokenStore` When 저장 → 읽기 → 삭제 → 읽기 Then 같은 값 → `nil`. 새 인스턴스로 읽어도 같은 값 (앱 재시작 시 유지)
- [ ] Given `DesignTokens` Then `warmOrange`의 RGB가 `#D9480F`, `starAmber`가 `#E67700`, `primary`가 `#A93200`, `onSurface`가 `#261814` (hex → 색 변환 확인)

### 빌드·설정
- [ ] Given 새 클론 + `Secrets.xcconfig` 없음 When `sh front/scripts/test.sh` Then `xcodegen generate`, Core `swift test`, 앱 `xcodebuild test`가 모두 성공한다 (키 없이도 빌드된다)
- [ ] Given Release 빌드 산출물 When `plutil -extract NSAppTransportSecurity xml1 -o - Tastile.app/Info.plist` Then 키가 없다. Debug 산출물에는 `NSAllowsLocalNetworking = true`만 있고 `NSAllowsArbitraryLoads`가 없다
- [ ] Given 저장소 When `git ls-files front` Then `Secrets.xcconfig`와 `*.xcodeproj`가 없고 `Secrets.example.xcconfig`의 `NAVER_MAP_CLIENT_ID`는 빈 값이다
- [ ] Given 사용자의 실제 Client ID 값 When `git grep -F <그 값>` (저장소 전체, 커밋 이력 포함 `git log -p -S <값>`) Then 결과 없음
- [ ] Given `front/project.yml` Then SPM 의존성은 `SPM-NMapsMap` 하나이고 버전이 정확히 고정돼 있다

### 시뮬레이터 수동 확인 (README 절차 1~4로 학습까지 마친 로컬 스택, 캡처를 `docs/img/ios-*.png`로)
- [ ] Given 비로그인 When 앱 실행(서울시청 줌 15) Then 번호 핀 20개, 시트 목록 20개, 칩 `인기순` 활성, 제목 `인기 서울 맛집 20`
- [ ] Given 지도를 끌어 옮김 Then 손을 뗀 뒤 약 0.3초 후 핀이 바뀐다. 빠르게 여러 번 옮겨도 마지막 위치 결과만 남는다 (gateway 로그로 취소된 요청 확인은 하지 않음)
- [ ] Given 핀 3을 누름 Then 목록 3번이 강조·보이는 위치로 스크롤. 목록 7번을 누르면 핀 7 강조 + 상세 화면
- [ ] Given 내 정보 > 개발자에 합성 유저 1000000 토큰 붙여넣기 When 지도로 돌아옴 Then 칩 `내 취향 추천`, 순서가 비로그인과 다르다 (웹 확인값: 1위 `종로 아침 한식당 4859`)
- [ ] Given 새 이메일로 가입 → 로그인 When 리뷰 3건 작성 후 지도를 조금 옮김 Then 칩이 `인기순`에서 `내 취향 추천`으로 바뀌고 목록 순서가 바뀐다 (`infra/e2e/review_changes_recommend.sh`와 같은 흐름)
- [ ] Given 같은 음식점에 두 번째 리뷰 Then `이미 리뷰를 남긴 곳이에요`
- [ ] Given 로그인 상태 When 앱 종료 후 다시 실행 Then 로그인 상태 유지 (Keychain)
- [ ] Given 붙여넣은 개발 토큰이 15분 지나 만료 When 지도 이동 Then "다시 로그인해 주세요" 배너, 칩 `인기순`, 핀이 비지 않는다
- [ ] Given `docker compose stop recommend` Then 앱은 정상(`인기순`, 서버 폴백). Given `docker compose stop gateway` Then 오류 배너 + 직전 핀 유지, gateway를 다시 켜고 `다시 시도`하면 복구
- [ ] Given `Secrets.xcconfig`의 키를 비움 Then 지도 대신 "네이버 지도 키 없음" 안내, 목록은 서울시청 기준 20개

## 비범위 (1단계)
- 백엔드·gateway·`contracts/` 변경 일체
- 2단계 백로그 전부 (아래)
- 토큰 갱신(refresh) — 결정 Q6에서 "갱신함"을 고르면 이 항목은 범위로 들어온다
- 탈퇴·서버 로그아웃·앱 최소 버전 확인(`/api/v1/meta/app`) — 로드맵 R1 API가 필요
- 실기기 실행, TestFlight, 앱 아이콘·런치 화면 다듬기, 다크 모드, 다국어(한국어만), 접근성 세부(Dynamic Type 대응은 기본 폰트 스타일 수준)
- 기기 위치 권한·"내 위치" 버튼 (로드맵: 위치정보법 검토 전 미사용. 시안 `my_location` 아이콘은 그리지 않는다)
- 타일 점 표시 (결정 Q4)
- UI 자동화 테스트(XCUITest), 스냅샷 테스트

## 2단계 백로그 (각각 별도 스펙, 대부분 백엔드 API가 먼저)
| # | 항목 | 필요한 백엔드 | 메모 |
|---|---|---|---|
| B1 | 추천 전략 직접 선택 (칩 전환) | place 추천에 `strategy` 요청 파라미터(예: `?strategy=popularity`) 추가, v1 안의 추가 | 1단계 칩을 누를 수 있게 바꾸기만 하면 된다 |
| B2 | 음식점 상세 API | `GET /api/v1/places/{id}` (기획서 §8에 있으나 미구현): 주소 등 | 메뉴·사진은 데이터 소스부터 없다 (SEMAS에 없음). 상세 화면의 대표 메뉴·사진 영역은 데이터 확보 전까지 보류 |
| B3 | 리뷰 확장 | 리뷰 스키마·API·이벤트 계약 확장: 항목별 평점(맛·위치·위생·화장실 위생), 화장실 여부, 재방문 의사, 방문 목적 태그(혼밥·데이트·모임), 웨이팅(바로 입장·조금 대기) | 태그는 상황별 추천의 학습 데이터가 된다 (`place.review-created` 스키마에 필드 추가 = 하위 호환). 상세 화면 집계(항목별 평점, 재방문 %)도 같이 |
| B4 | 내 리뷰 목록·수정 | `GET /api/v1/places/reviews/me`(가칭), 리뷰 수정 API, 수정 시 통계 재집계·이벤트 | 현재 리뷰는 `(user, restaurant)` 유일이고 수정·삭제가 비범위 |
| B5 | 소셜 로그인 (카카오·Apple·구글) | auth에 OAuth/ID 토큰 검증, 계정 연동 테이블 | **App Store 규정: 서드파티 소셜 로그인을 넣으면 Sign in with Apple도 제공해야 한다** (로드맵 쟁점 표). 이메일 로그인 유지 여부도 결정 |
| B6 | 동네 이름 (시트 제목 "을지로 · 종로 일대") | 서버가 NCP Reverse Geocoding을 대신 호출 (Client Secret은 서버에만, [web-map-page.md](web-map-page.md) 원칙) | 앱에 Secret을 넣지 않는다 |
| — | R1 API 연동 | 탈퇴, 로그아웃, 리프레시 재사용 감지, `meta/app` 최소 버전 | 출시(R4)에 필수. 2단계 앱 작업과 묶어 진행 |

## 결정 사항

| # | 결정 (추천) | 이유 | 버린 대안 |
|---|---|---|---|
| Q1 | **XcodeGen** (`project.yml` 커밋, `.xcodeproj`는 생성물로 gitignore) | 에이전트가 YAML을 고치고 `xcodegen generate`로 재생성할 수 있다. `.pbxproj` 병합 충돌·수작업 편집(파일 추가마다 UUID)이 없다. Homebrew 한 줄 설치 | `.xcodeproj` 커밋: Xcode GUI 없이 파일 추가가 사실상 불가하고 diff를 읽을 수 없다. Tuist: 기능이 많지만 Swift DSL·자체 캐시·버전 관리가 1인 MVP에 과하다. 순수 SPM 패키지 앱: iOS 앱 번들·Info.plist·서명 설정이 불편하다 |
| Q2 | 최소 **iOS 17** | `@Observable`, `NavigationStack`, 시트 detent를 바로 쓴다. 출시 목표(2027-01) 시점 기기 대부분이 17 이상일 것으로 본다(미확인) | iOS 16: `ObservableObject`로 써야 해 코드가 길어진다. iOS 18: 이득이 작고 대상이 줄어든다 |
| Q3 | 번들 ID `com.llamaw.tastile` | NCP 등록·Apple 앱 레코드에 같은 값이 쓰인다. 나중에 바꾸면 두 곳을 다시 등록 | 사용자가 보유한 도메인 역순(있다면 그쪽이 낫다) |
| Q4 | **타일 점은 앱에 넣지 않고 `tileRange`도 옮기지 않는다** | 시안 지도 홈에 없고, 모바일 화면에 20개 핀 + 점 수백 개는 읽기 어렵다. 쓰지 않는 함수를 옮기면 죽은 코드가 된다(요청받지 않은 기능 금지). 브리프의 "타일 계산"은 이 결정으로 뺀다 | 웹처럼 줌 13~18에서 점 표시: 타일 캐시 시연이 되지만 시안과 다르고, 네이버 iOS SDK 줌이 표준 XYZ 줌과 같은지 다시 확인해야 한다 |
| Q5 | **시스템 폰트**로 시작 (크기·굵기·행간은 토큰대로) | 폰트 파일(OFL)을 번들에 넣지 않아도 한글이 깔끔하고, 앱 크기·라이선스 표기 부담이 없다 | Noto Sans KR·Red Hat Mono 번들: 시안과 똑같아지지만 수 MB 증가, OFL 고지 필요. 2단계에서 교체 가능 |
| Q6 | **토큰 갱신 없음, 401이면 로그아웃** (브리프 그대로) | 웹과 같은 단순 정책. 단일 갱신(single-flight)·재사용 감지 연동은 R1과 함께 설계하는 편이 맞다 | 401 시 `/auth/refresh` 1회 후 재시도: API가 이미 있어 백엔드 변경 없이 가능하고, 15분마다 재로그인하는 불편이 사라진다. **사용성 차이가 커서 승인 질문으로 남긴다** (고르면 Core에 single-flight 갱신 + 단위 테스트 3개 추가, 약 +1.5시간) |
| Q7 | **CI 없음, 로컬 `test.sh`만** — 2026-12-09 사용자 최종 결정 ("무조건 로컬로만") | macOS 러너 비용 0, 개인 프로젝트라 PR 전에 로컬에서 돌린 결과를 PR 본문에 붙이는 것으로 대신한다 | Core만 macOS/Linux CI: 사용자 결정으로 하지 않음 |
| Q8 | 리뷰 본문 상한은 **서버와 같은 1000자** | 서버가 정본이다. 시안의 `0 / 300`은 시안 값일 뿐 | 300자: 서버보다 엄격한 클라이언트 규칙이 생겨 두 곳이 어긋난다 |
| Q9 | 상태 모델(`MapModel` 등)을 Core 패키지에 둔다 | 디바운스·취소·401 분기를 시뮬레이터 없이 `swift test`로 검증 (팀 규칙: 단위 테스트 위주) | 모델을 앱 타깃에: 시뮬레이터에서만 테스트 가능, 느리다 |
| Q10 | 서드파티 의존성은 NMapsMap 하나 | URLSession async·Security 프레임워크로 충분하다 | Alamofire, KeychainAccess: 이 규모에 이득이 없다 |

## 문서 이탈 (근거 위치)
- [app-store-release-roadmap.md](../plan/app-store-release-roadmap.md) R3·결정 14: Expo(React Native), 위치 `seoul_restaurant_recsys_app/`, 지도 `react-native-maps`(Apple 지도, 키 불필요), `expo-secure-store`, Jest, `web/lib.js`를 TypeScript로 복사, `ci-app` → 이 문서는 **SwiftUI, `front/`, 네이버 지도 iOS SDK(키·Bundle ID 등록 필요), Keychain, XCTest, `lib.js` 규칙을 Swift로 옮김, CI 없음(로컬 `test.sh`만)**. 2026-12-09 사용자 결정에 따른 것이고, 로드맵 문구 정리는 팀장 몫
- 로드맵 R3 화면 목록의 "설정(로그아웃, 탈퇴)"과 시작 시 `meta/app` 확인: 1단계는 클라이언트 로그아웃만 하고 탈퇴·버전 확인은 R1 뒤로. **탈퇴가 없으므로 1단계 앱은 App Store 심사에 낼 수 없다** (로드맵 쟁점 "계정 삭제 필수")
- 로드맵 R3 "앱이 처음부터 운영 서버를 보고 만들어진다(R1 → R2 → R3)": 사용자 결정으로 로컬 서버를 먼저 본다. Release `API_BASE_URL`은 비워 두고 배포 스펙에서 채운다
- [CLAUDE.md](../../CLAUDE.md) 서비스 표·기획서 §3.2 리포 구조: `front/`(iOS 클라이언트) 없음. 클라이언트라 "서비스 4개 상한"과 무관
- [spec/convention/code-style.md](../convention/code-style.md): Swift 절이 없다. 승인 시 "Swift (front)" 절 추가 제안(XcodeGen, Core는 Foundation만, `swift test`/`xcodebuild test`, 서드파티 최소)
- [architecture.md](../convention/architecture.md)는 백엔드 서비스용이다. 앱은 위 "계층"처럼 축소 적용(Core = domain+application+포트, 앱 타깃 = 어댑터+화면)하며 규약 문서에는 아직 없다
- [web-map-page.md](web-map-page.md)와 다른 점: 토큰을 메모리가 아니라 Keychain에 둔다(모바일은 재실행 시 유지가 기대 동작), 타일 점 없음(Q4), 지도 보호가 Web 서비스 URL이 아니라 iOS Bundle ID 등록
- 시안과 다른 점: 소셜 로그인 → 이메일, 리뷰 본문 300 → 1000자(Q8), 칩은 표시만, 시트 제목의 동네 이름 없음, 상세의 주소·메뉴·사진·항목별 평점·이용 정보 없음, `my_location` 버튼 없음

## 태스크 (시간 단위, 혼자 기준)
| 순서 | 태스크 | 시간 | 끝 기준 |
|---|---|---|---|
| T0 | (사람) Xcode 설치·`xcode-select` 전환, `brew install xcodegen`, NCP 콘솔에 iOS Bundle ID 등록, `Secrets.xcconfig` 작성 | 0.5h | `xcodebuild -version` 동작 |
| T1 | 골격: `project.yml`, xcconfig 4개, Info.plist 2개, 빈 탭 앱, `TastileCore` 패키지, `scripts/test.sh`, `.gitignore`, `front/README.md` | 2h | 빈 테스트 1개로 `test.sh` 통과, 빌드·설정 인수 조건 |
| T2 | Core 순수 함수 TDD: Geo, 응답 디코딩, `classifyError`, CategoryLabel, RatingFormat, ReviewDraft | 2h | Core 순수 함수 인수 조건 |
| T3 | Core HTTP: 요청 만들기, `APIClient`(URLSession), `X-Request-Id` 보관 (URLProtocol 스텁 테스트) | 1.5h | 요청 만들기 인수 조건 |
| T4 | 세션: `SessionModel` TDD + `KeychainTokenStore`(앱 타깃 테스트) | 1.5h | 세션·Keychain 인수 조건 |
| T5 | 지도 홈: `MapModel` TDD(디바운스·취소·401·오류) → `NaverMapView` 어댑터, 번호 핀, 하단 시트, 칩, 키 없음 대체 화면 | 3h | 상태 모델 인수 조건 + 수동 확인 1~3 |
| T6 | 로그인·가입·내 정보(개발자 영역 포함) 화면 | 1.5h | 수동 확인 4, 7, 8 |
| T7 | 식당 상세 + 리뷰 쓰기 (`ReviewModel` TDD) | 2h | 수동 확인 5, 6 |
| T8 | 디자인 토큰 적용, 내 리뷰 빈 상태, 탭바 | 1h | 디자인 토큰 테스트 |
| T9 | 수동 확인 전부, 캡처 `docs/img/ios-*.png`, README "iOS 앱" 절 | 1.5h | 수동 확인 9, 10 + 캡처 |

합계 약 16.5시간(집중 2일). Q6 "갱신함"이면 +1.5시간.

**밀리면 뒤로**: T8의 디자인 다듬기(토큰 상수는 유지, 그림자·모션 세부) → 상세 화면의 위치 미리보기 지도 → 개발자 영역의 `X-Request-Id` 복사. **빼지 않는 것**: 지도 홈(추천 핀·목록·디바운스/취소), 로그인→리뷰→추천 변화 흐름, Core 단위 테스트, 키 비커밋.

## 승인 필요 질문
1. (Q1) 프로젝트 생성: XcodeGen, `.xcodeproj` 비커밋
2. (Q2) 최소 iOS 17
3. (Q3) 번들 ID `com.llamaw.tastile` (보유 도메인이 있으면 그 역순)
4. (Q4) 타일 점을 앱에서 빼고 `tileRange`를 옮기지 않음 (브리프의 "타일 계산" 항목을 뺌)
5. (Q5) 시스템 폰트로 시작, Noto Sans KR·Red Hat Mono 번들은 나중
6. (Q6) 토큰 갱신: 401이면 로그아웃(브리프대로) / 401이면 갱신 1회 후 재시도(+1.5시간, 백엔드 변경 없음)
7. (Q7) **결정됨 (2026-12-09 사용자)**: CI 없음, 로컬 `front/scripts/test.sh`만
8. (Q8) 리뷰 본문 상한 1000자 (시안 300자 대신 서버 값)
9. 로드맵 R3의 Expo 관련 문구·결정 14를 이 문서 기준으로 고치고, `CLAUDE.md`·기획서 리포 구조에 `front/`, `code-style.md`에 Swift 절을 추가할지 (팀장 수정)

## 근거가 약한 부분
- **네이버 지도 iOS SDK**: 공식 가이드([시작하기](https://navermaps.github.io/ios-map-sdk/guide-ko/1.html), 2026-12-09 확인)에 SPM(`https://github.com/navermaps/SPM-NMapsMap`)과 CocoaPods가 둘 다 공식 배포로 적혀 있고, 키는 Info.plist `NMFNcpKeyId` 또는 `NMFAuthManager.shared().client = NMFNcpKeyClient(ncpKeyId:)`(기존 `ncpKeyId` 직접 설정은 deprecated), 콘솔에 iOS Bundle ID 등록·Dynamic Map 선택이 필요하다(틀리면 401, 미선택은 429). **최신 SDK 버전과 SPM 저장소 내용은 확인하지 못했다**. 가이드의 "iOS 9 이상"은 오래된 문구일 수 있다 → T1에서 `Package.swift`의 플랫폼 하한 확인
- `contentInset`/`contentBounds`로 시트에 가려진 영역을 빼는 방식은 NMapsMap API 이름의 기억에 근거한다. T5에서 다르면 화면 높이에서 시트 높이를 뺀 영역의 좌표를 `projection`으로 구하는 방식으로 바꾼다
- NMapsMap은 동적 xcframework만 배포되고 정적 링크를 지원하지 않는다고 가이드에 있다. XcodeGen의 SPM 의존성 기본 설정과 충돌하는지는 T1에서 확인
- `swift test`로 Core를 돌리려면 Xcode 툴체인이 필요하다(CommandLineTools만으로는 XCTest가 없을 수 있음). T0의 `xcode-select` 전환이 선행
- 시뮬레이터 → `localhost:9000` 접근, Debug `NSAllowsLocalNetworking`만으로 `http://localhost`가 허용된다는 것은 iOS 동작에 대한 기억이다. 수동 확인 1에서 바로 드러난다
- iOS 17 이상 점유율, macOS 러너 과금 배수는 확인하지 않았다
- 리뷰 작성 직후 `als` 전환은 worker fold-in(비동기) 뒤라 즉시가 아닐 수 있다. 수동 확인 5는 "리뷰 후 지도를 조금 옮김"으로 시간 여유를 둔다
- 시안 png는 지도 홈만 직접 봤고, 나머지 4화면은 html 텍스트로 구성만 확인했다
