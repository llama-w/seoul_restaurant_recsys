# 간단한 지도 페이지
- 서비스: web (정적 파일), gateway / 관련 일차: 8 (D7-T4에서 이월)
- 상태: 승인됨 (2026-11-28), 8일차 변경 승인됨 (2026-12-08, 타일 상한 30·점 스타일 추가 승인): 배경 지도를 VWorld+Leaflet에서 네이버 지도 JS API v3로 바꾼다 (아래 "8일차 변경")
- 승인 질문: [infra-observability](infra-observability.md)의 "7일차 승인 질문" 1, 8번

## 목적
지도를 움직이면 화면 안 개인화 추천이 바뀌는 것을 브라우저에서 보여 준다 (포트폴리오 시연·캡처용). 백엔드가 본체이므로 페이지는 최소로 만든다.

## 동작

### 서빙
- `web` 컨테이너: `nginx` alpine 이미지(태그 고정), `app` profile. 정적 파일 `web/`을 읽기 전용으로 마운트하고 호스트 포트는 열지 않는다
- gateway에 라우트 `/map` → `http://web:80`(`strip_path: false`)을 추가한다. 경로는 `["/map/", "~/map$"]` (2026-12-08 구현 중 추가: 접두사 `/map`만 쓰면 `/mapx`도 web으로 가 catch-all 404 봉투 대신 nginx 404가 된다) 페이지는 `http://localhost:9000/map/`에서 열리고 API(`/api/v1/...`)와 **같은 출처**라 CORS가 필요 없다
- `web`은 앱 서비스가 아니다 (Kong처럼 인프라 컨테이너). "서비스 4개 상한"에 들어가지 않는다

### 배경 지도 (8일차 변경)
- 지도 라이브러리: **네이버 지도 JS API v3** (네이버 클라우드 플랫폼 Maps, Dynamic Map). 스크립트 `https://oapi.map.naver.com/openapi/v3/maps.js?ncpKeyId=<Client ID>`를 `config.js`가 읽은 값으로 동적으로 붙인다. 기본 좌표계가 웹 메르카토르라 화면 경계 → 타일 번호 계산(`lib.js`)은 그대로 쓴다
- **프록시하지 않는다**: Dynamic Map은 Client ID만 쓰고, Client ID는 브라우저에 노출되는 값이다. 보호는 NCP 콘솔의 **Web 서비스 URL 등록**(`http://localhost:9000`)으로 한다. 지도 스크립트·타일을 Kong이나 nginx로 대신 받는 것은 하지 않는다 (약관·리퍼러 검사)
- Client Secret이 필요한 API(Geocoding, Static Map, Directions)는 이번 범위에 없다. 나중에 쓰면 Secret은 서버(place 또는 별도 어댑터)에만 두고 서버가 대신 호출한다
- 키 주입: 사용자가 `.env.example`을 `.env.dev`로 복사해 `NAVER_MAP_CLIENT_ID=`에 값을 넣는다 → `docker-compose.yml`은 `NAVER_MAP_CLIENT_ID: ${NAVER_MAP_CLIENT_ID:-}`로 `web`에 넘긴다 → 컨테이너 시작 스크립트(`/docker-entrypoint.d/40-config.sh`)가 `window.TASTILE_CONFIG = { naverClientId: "..." }`를 담은 `config.js`를 컨테이너 안에 만든다. 저장소에는 키도 `config.js`도 없다 (`.env.example`에는 빈 `NAVER_MAP_CLIENT_ID=`, `NAVER_MAP_CLIENT_SECRET=` 두 줄. 사용자가 `.env.dev`에 직접 채운다)
- `NAVER_MAP_CLIENT_SECRET`은 자리만 둔다: 이번에는 어떤 컨테이너에도 넘기지 않는다. 특히 `web` 컨테이너 환경변수와 `config.js`에는 절대 들어가지 않는다. 나중에 Secret이 필요한 API를 쓸 때 서버 컨테이너에만 넘긴다
- 키가 비어 있으면 지도 스크립트를 부르지 않고 "네이버 지도 키 없음 (.env.dev의 NAVER_MAP_CLIENT_ID)" 안내를 보여 준다. 추천 목록(옆 패널)은 키 없이도 서울시청 기본 화면 bbox로 동작한다 (테스터·CI용)
- 시작 위치: 서울시청 (37.5665, 126.9780), 줌 15

### 로그인
- 화면 위 패널: 이메일·비밀번호로 `POST /api/v1/auth/login` → 액세스 토큰을 **메모리(JS 변수)에만** 둔다 (새로고침하면 로그아웃)
- "토큰 붙여넣기" 칸: 합성 유저(`issue_dev_token --sub 1000000`)의 개발 토큰을 붙여 `als` 추천을 시연한다. 합성 유저는 비밀번호 계정이 없기 때문
- 로그아웃 버튼: 토큰을 지운다
- API가 `401`(`GATEWAY_INVALID_TOKEN`)이면 토큰을 지우고 "다시 로그인" 표시. 가입 화면은 만들지 않는다

### 추천 표시
- 지도 이동·확대가 끝나면(네이버 `idle` 이벤트, 300ms 디바운스) `GET /api/v1/places/recommend?bbox=<화면>&limit=20`, 토큰이 있으면 `Authorization: Bearer`
- 결과: 순위 번호가 붙은 마커 20개 + 옆 목록(순위, 이름, 업종, 평점·리뷰 수). 마커와 목록 항목을 누르면 서로 강조
- 상태 줄: `strategy`(`als`/`popularity`), 응답 시간, 응답 헤더 `X-Request-Id` (대시보드 `요청 id`에 붙여 넣어 로그를 볼 수 있게. 복사 버튼)
- 이전 요청이 끝나기 전에 다시 움직이면 이전 요청을 취소(`AbortController`)하고 마지막 결과만 그린다

### 타일 표시
- 줌 13~18일 때만: 화면을 덮는 현재 줌(정수)의 타일 번호를 계산해 `GET /api/v1/places/tiles/{z}/{x}/{y}`를 타일마다 호출하고 결과를 점으로 그린다 (2026-12-08 변경: 지름 8px, 진한 색 `#d9480f`, 흰 테두리 1px, 불투명도 0.9 — 네이버 지도 위에서 보이게. 추천 마커보다 작고 아래에 둔다) (추천이 아닌 "영역 안 인기 음식점 전체")
- 한 번에 최대 **30타일** (2026-12-08 변경, 원안 12: 데스크톱 지도 1060×816px도 약 5×4~6×5타일이라 들어간다). 넘으면 그리지 않고 "확대하세요" 표시
- 상태 줄에 이번 이동의 `X-Cache` 개수(`HIT n / MISS n / BYPASS n`)
- 줌 13 미만이면 타일 호출 없음

### 파일
| 파일 | 내용 |
|---|---|
| `web/index.html` | 레이아웃, `config.js`·`app.js` 로드 (네이버 지도 스크립트는 `app.js`가 키가 있을 때만 붙임) |
| `web/app.js` | 지도(`naver.maps.Map`, `Marker`, `idle` 이벤트)·로그인·호출·그리기 (DOM 의존) |
| `web/lib.js` | 순수 함수: bbox 문자열, 화면 → 타일 범위, 응답 파싱, 오류 분류 (ES 모듈) |
| `web/lib.test.mjs` | `node --test` 단위 테스트 |
| `web/style.css` | 최소 스타일 |
| `web/docker-entrypoint.d/40-config.sh` | `config.js` 생성 |
| `web/nginx.conf` | `/map/` 정적 서빙, `config.js`는 생성 위치에서 |

## 인수 조건

### 순수 함수 (`docker run --rm -v ./web:/w node:22-alpine node --test /w/lib.test.mjs`)
- [x] Given 지도 경계 (서→동 126.97~126.99, 남→북 37.56~37.57) When bbox 문자열 Then `126.97,37.56,126.99,37.57` (`minLng,minLat,maxLng,maxLat`, 소수 6자리)
- [x] Given 서울시청 한 점과 줌 16 When 타일 범위 Then (55883, 25378)을 포함
- [x] Given 줌 12 When 타일 범위 Then 빈 목록 (호출 없음)
- [x] Given 31타일을 덮는 화면 Then "too-many" 결과 (호출 없음), 30타일은 통과
- [x] Given 지도 영역 1060×816px, 줌 16 (브라우저) Then "확대하세요" 없이 타일 점이 그려지고 캡처에서 점이 식별된다 (2026-12-08 D8-T1c: 줌 16 타일 20개, 점 463개, `map-tiles-z16.png`)
- [x] Given 줌 15.6 Then 타일 계산은 줌 15 (내림)
- [x] Given 지도 경계가 비어 있음(남==북 또는 서==동, 숫자가 아님) When 호출 전 검사 Then 추천·타일을 호출하지 않는다 (2026-12-08 D8-T1b 추가: 지도 크기 0일 때 bbox 400 재현)
- [x] Given `{code:200,result:{strategy:"als",items:[...]}}` When 파싱 Then 순위가 1부터 붙은 목록과 `als`
- [x] Given `401` + `GATEWAY_INVALID_TOKEN` When 오류 분류 Then `auth-expired` (토큰을 지우는 분기)
- [x] Given 502 Kong 기본 형식(`{"message": ...}`) When 오류 분류 Then `upstream` (래퍼가 아니어도 깨지지 않음)

### 서빙 (Docker, `gateway/smoke.sh`에 추가)
- [x] Given 전체 기동 When `GET :9000/map/` Then `200`, `text/html`, 본문에 `config.js`와 `app.js`
- [x] Given `NAVER_MAP_CLIENT_ID=test-key` When `GET :9000/map/config.js` Then 본문에 `test-key`
- [x] Given 키 없음 When `GET :9000/map/config.js` Then `naverClientId: ""`
- [x] Given `git grep -n NAVER_MAP_CLIENT_ID` Then `.env.example`(빈 값)·`docker-compose.yml`·`web/`·테스트 스크립트(`gateway/smoke.sh`, 값 없음)·문서에만 있고 값이 들어간 곳이 없다
- [x] Given `.env.example` Then `NAVER_MAP_CLIENT_ID=`와 `NAVER_MAP_CLIENT_SECRET=`가 둘 다 빈 값으로 있다
- [x] Given `NAVER_MAP_CLIENT_SECRET=test-secret`로 기동 When `docker compose config`의 `web` 환경변수와 `GET :9000/map/config.js` Then 어디에도 `test-secret`이 없다 (`docker-compose.yml`에 `NAVER_MAP_CLIENT_SECRET` 참조 없음)
- [x] Given `GET :9000/map/app.js` Then 네이버 지도 스크립트 URL은 있으나 `oapi.map.naver.com`을 Kong·nginx 라우트로 받는 설정이 없다 (프록시 없음)
- [x] Given `GET :9000/map/../api` 같은 경로 조작 Then 정적 파일 밖을 읽지 않는다 (nginx 기본 정규화, `404` 또는 API 라우팅)
- [x] Given `GET :9000/` Then 여전히 `404 GATEWAY_NOT_FOUND` (catch-all 유지)
- [x] Given `git ls-files web` Then `config.js`가 없다

### 브라우저 (수동, 캡처를 PR·README에)
- [x] Given 비로그인 When 서울시청 줌 15 Then 추천 마커 20개, 상태 줄 `popularity`
- [x] Given 합성 유저 개발 토큰 붙여넣기 When 같은 화면 Then 상태 줄 `als`, 순서가 비로그인과 다르다
- [x] Given 상태 줄의 `X-Request-Id` When 대시보드 `요청 id`에 입력 Then gateway·place·recommend 로그가 나온다
- [x] Given 줌 16에서 지도를 조금 옮겼다 되돌림 Then 두 번째 이동의 타일 `X-Cache`가 대부분 `HIT`

## 비범위
- 리뷰 작성 UI, 가입 UI, 음식점 상세 화면, 카테고리 필터
- 토큰 갱신(refresh), 토큰 저장(localStorage·쿠키)
- 모바일 레이아웃, 프론트 빌드 도구(번들러, 프레임워크), 프론트 e2e 테스트
- 줌아웃 시 클러스터링·집계 표시 (기획서 "줌 레벨 전략 고도화", 1주일 이후)
- CORS 설정 (같은 출처라 불필요)

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| `web` nginx를 Kong `/map` 뒤에 둠 | 같은 출처라 CORS가 필요 없고, 클라이언트 단일 진입점(:9000)이 유지된다 | 호스트에서 `python -m http.server` + Kong CORS 플러그인: 출처 두 개, CORS 설정 추가. place의 Spring 정적 리소스: 프론트가 place 배포에 묶인다. Kong이 직접 정적 파일 서빙: OSS 선언형 설정으로는 어색함 |
| 네이버 지도 JS API v3 (8일차 변경) | 한국 지도 품질, 거리뷰(파노라마), iOS·Android SDK가 있어 나중 앱과 같은 지도를 쓸 수 있다. 백엔드는 위경도·타일 번호만 쓰므로 지도 제공사와 무관 | VWorld+Leaflet(원안): 거리뷰·모바일 SDK 없음. 카카오맵: 동급, 사용자 선택으로 네이버. Leaflet에 네이버 타일 URL 직접: 공개 API가 아니라 약관 위반 소지 |
| Client ID는 기동 시 `config.js`로 주입, 프록시 없음 | Client ID는 원래 브라우저에 노출되는 값이고 보호는 서비스 URL 등록으로 한다. 비밀값 커밋 금지 규칙에 맞춰 저장소에는 넣지 않는다. gateway 공개키 렌더(`render.sh`)와 같은 방식 | 지도 스크립트·타일 프록시: 숨길 비밀이 없고 약관·리퍼러 검사와 충돌. 페이지에서 키 입력: 시연마다 입력 |
| 키 없으면 지도 없이 목록만 | 키 없는 환경(테스터, CI)에서도 추천 호출·목록이 동작 | OSM 배경 대체: 지도 라이브러리가 둘이 되어 코드가 늘어남 |
| 토큰은 메모리에만 | XSS 시 노출 면을 줄이고, 시연 페이지라 새로고침 로그아웃이 문제 아님 | localStorage: 편하지만 규약상 근거 없이 토큰을 남김 |
| 로그인 폼 + 토큰 붙여넣기 | 새 유저는 항상 인기순이라 개인화 시연에는 합성 유저 토큰이 필요 | 로그인 폼만: `als`를 못 보여 줌 |
| 순수 함수를 `lib.js`로 분리해 `node --test` | DOM 없이 단위 테스트 (팀 규칙: 단위 테스트 위주). Node는 컨테이너로 실행해 설치 불필요 | 테스트 없음: 규칙 위반. Playwright: 범위 초과 |

### 기존 문서와 어긋남
- `gateway-kong.md`: 라우트 `/map` → `web` 추가. "CORS는 지도 페이지 출처가 정해질 때" → 같은 출처로 정해져 CORS를 넣지 않는다
- 기획서 §3 아키텍처·§3.2 리포 구조: `web/` 폴더와 `web` 컨테이너 없음 (추가 필요, 팀장). README 아키텍처의 "지도 클라이언트(VWorld 타일)"는 네이버 지도로 고친다 (8일차 변경)

## 수동 확인 결과 (D8-T1b, 2026-12-08)
NCP 콘솔 수정 후 Chrome(Playwright로 조작, 지도 영역 1060×816px)에서 `http://localhost:9000/map/`을 열어 확인했다. 캡처: `docs/img/map-popularity.png`, `map-als.png`, `map-tiles-z16.png` (README "지도 페이지")
- **지도가 보이지 않던 결함 (수정)**: 네이버 지도가 `#map`에 inline `position: relative`를 넣어 `inset: 0`이 무시되고 높이가 0이 됐다. 그 상태의 `getBounds()`는 남==북이라 추천이 `400 bbox의 최소값은 최대값보다 작아야 합니다`. `#map`에 `width/height: 100%`를 주고, 경계가 비어 있으면 호출하지 않는 `isUsableBounds`(순수 함수, 테스트 추가)를 넣었다
- 비로그인 서울시청 줌 15: 마커 20개, 목록 20개, `popularity`. 마커 3을 누르면 목록 3번이, 목록 7번을 누르면 마커 7이 강조된다
- 합성 유저 1000000 토큰: `als`, 마커 20개. 1위가 `종로 별빛 치킨 13`(인기순) → `종로 아침 한식당 4859`(als)로 순서·구성 모두 다르다
- 대시보드 `요청 id`에 als 요청의 `X-Request-Id`를 넣으니 로그 패널에 gateway(`/api/v1/places/recommend` 200)·place(같은 경로, `userId 1000000`)·recommend(`/internal/v1/rank`) 3줄이 나왔다
- 줌 16 (지도 500×704px, 아래 "타일 12개 상한" 참고): 첫 표시 12타일 MISS 12 → 옮김 HIT 12 → 되돌림 HIT 12. 타일 목록에 (55883, 25378) 포함
- **네이버 줌 == 표준 XYZ 줌**: 같은 크기(1060×816)의 네이버 지도를 서울시청에 줌 15·16으로 만들어 `getBounds()`와 `boundsAround(center, zoom, w, h)`를 비교하니 네 경계 차가 최대 3.4e-8도(네이버가 소수 7자리로 반올림)였다. `getZoom()`은 정수 15·16 그대로. 서울시청 한 점의 줌 16 타일은 (55883, 25378). `lib.js` 변경 없음

### D8-T1c (2026-12-08, 타일 상한 30·점 스타일)
같은 방식(창 1400×860, 지도 영역 1060×816px)으로 다시 확인하고 캡처 3장을 이 크기로 다시 찍었다.
- 서울시청 줌 15 (비로그인·als 모두): 타일 25개 `HIT 25`, 점 1524개, "확대하세요" 없음
- 줌 16 (더블클릭): 타일 20개 (첫 표시 `MISS 20`, 다시 찍을 때 `HIT 20`), 점 463개, "확대하세요" 없음
- 점의 계산된 스타일: 8×8px, `rgb(217, 72, 15)`, `1px solid rgb(255, 255, 255)`, 불투명도 0.9, 점 zIndex 1 (추천 마커 80~99보다 아래)
- als 1위 `종로 아침 한식당 4859` 그대로. `node --test` 22/22, `gateway/smoke.sh` passed 63 failed 0

## 근거가 약한 부분
- 네이버 지도 스크립트 파라미터 이름: **`ncpKeyId`로 확인** (2026-12-08, [NAVER Maps API v3 튜토리얼](https://navermaps.github.io/maps.js.en/docs/tutorial-1-Getting-Client-ID.html): NCP 서비스 개편으로 `ncpClientId` → `ncpKeyId`. 실제로 `ncpClientId`로 인증을 부르면 400). 무료 사용량·상업적 이용 조건은 미확인
- Web 서비스 URL: [NCP Maps 문제 해결](https://guide.ncloud-docs.com/docs/maps-troubleshoot)은 "포트 번호와 URI를 뺀 호스트 도메인만" 등록하라고 하지만, **실측으로는 포트 포함 `http://localhost:9000` 등록이 동작한다** (2026-12-08: `oapi.map.naver.com/v3/auth?ncpKeyId=<키>&url=http://localhost:9000/map/` → 200, `url=http://localhost/map/` → 401)
- 키 인증이 실패하면(`navermap_authFailure`) 지도를 버리고 키 없을 때처럼 서울시청 기본 화면으로 목록만 보여 준다 (2026-12-08 구현 중 추가: 실패한 지도의 경계가 비어 bbox 400이 났다)
- 네이버 지도 줌 값이 표준 XYZ 줌과 같은지: **같음으로 확인** (위 "수동 확인 결과")
- `localhost:9000`이 Web 서비스 URL로 등록되는지(포트 포함 여부): **등록·동작 확인** (위 Web 서비스 URL 실측)
- **타일 12개 상한이 데스크톱 화면에 작다** (2026-12-08 D8-T1b 발견 → 같은 날 사용자 승인으로 30개로 상향, 점 스타일 변경): 256px 타일이라 덮는 타일 수는 줌과 무관하게 화면 픽셀로 정해진다 (약 (W/256+1)×(H/256+1)). 지도 영역 1060×816px에서는 모든 줌에서 12개를 넘어 (상한 12일 때) "확대하세요"만 나왔다. D8-T1b 확인은 창을 줄여(지도 500×704px) 했고, 상한 30 적용 뒤 D8-T1c에서 1060×816px 그대로 다시 확인했다 (최대 6×5 = 30타일)
- 줌 15 화면에서 추천 후보 500개 상한에 걸리면 화면 가장자리 음식점이 빠질 수 있다 (추천 스펙의 기존 동작)
