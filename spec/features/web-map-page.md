# 간단한 지도 페이지
- 서비스: web (정적 파일), gateway / 관련 일차: 7 (D7-T4, 밀리면 8일차)
- 상태: 승인됨 (2026-11-28)
- 승인 질문: [infra-observability](infra-observability.md)의 "7일차 승인 질문" 1, 8번

## 목적
지도를 움직이면 화면 안 개인화 추천이 바뀌는 것을 브라우저에서 보여 준다 (포트폴리오 시연·캡처용). 백엔드가 본체이므로 페이지는 최소로 만든다.

## 동작

### 서빙
- `web` 컨테이너: `nginx` alpine 이미지(태그 고정), `app` profile. 정적 파일 `web/`을 읽기 전용으로 마운트하고 호스트 포트는 열지 않는다
- gateway에 라우트 `/map` → `http://web:80`(`strip_path: false`)을 추가한다. 페이지는 `http://localhost:9000/map/`에서 열리고 API(`/api/v1/...`)와 **같은 출처**라 CORS가 필요 없다
- `web`은 앱 서비스가 아니다 (Kong처럼 인프라 컨테이너). "서비스 4개 상한"에 들어가지 않는다

### 배경 지도
- 지도 라이브러리: Leaflet 1.9.4 (unpkg, 버전 고정). 기본 좌표계가 XYZ 웹 메르카토르라 타일 API(`place-tile-cache.md`)와 번호가 같다
- VWorld 배경 타일: `https://api.vworld.kr/req/wmts/1.0.0/{key}/Base/{z}/{y}/{x}.png`
- 키는 `.env.dev`의 `VWORLD_API_KEY`를 compose가 `web`에 넘기고, 컨테이너 시작 스크립트(`/docker-entrypoint.d/`)가 `window.TASTILE_CONFIG = { vworldKey: "..." }`를 담은 `config.js`를 컨테이너 안에 만든다. 저장소에는 키도 `config.js`도 없다 (`.env.example`에 빈 `VWORLD_API_KEY=`만 추가)
- 키가 비어 있으면 OpenStreetMap 타일(`https://tile.openstreetmap.org/{z}/{x}/{y}.png`, 저작자 표시)로 대신하고 화면 위에 "VWorld 키 없음" 표시
- 시작 위치: 서울시청 (37.5665, 126.9780), 줌 15

### 로그인
- 화면 위 패널: 이메일·비밀번호로 `POST /api/v1/auth/login` → 액세스 토큰을 **메모리(JS 변수)에만** 둔다 (새로고침하면 로그아웃)
- "토큰 붙여넣기" 칸: 합성 유저(`issue_dev_token --sub 1000000`)의 개발 토큰을 붙여 `als` 추천을 시연한다. 합성 유저는 비밀번호 계정이 없기 때문
- 로그아웃 버튼: 토큰을 지운다
- API가 `401`(`GATEWAY_INVALID_TOKEN`)이면 토큰을 지우고 "다시 로그인" 표시. 가입 화면은 만들지 않는다

### 추천 표시
- 지도 이동·확대가 끝나면(`moveend`, 300ms 디바운스) `GET /api/v1/places/recommend?bbox=<화면>&limit=20`, 토큰이 있으면 `Authorization: Bearer`
- 결과: 순위 번호가 붙은 마커 20개 + 옆 목록(순위, 이름, 업종, 평점·리뷰 수). 마커와 목록 항목을 누르면 서로 강조
- 상태 줄: `strategy`(`als`/`popularity`), 응답 시간, 응답 헤더 `X-Request-Id` (대시보드 `요청 id`에 붙여 넣어 로그를 볼 수 있게. 복사 버튼)
- 이전 요청이 끝나기 전에 다시 움직이면 이전 요청을 취소(`AbortController`)하고 마지막 결과만 그린다

### 타일 표시
- 줌 13~18일 때만: 화면을 덮는 현재 줌(정수)의 타일 번호를 계산해 `GET /api/v1/places/tiles/{z}/{x}/{y}`를 타일마다 호출하고 결과를 회색 작은 점으로 그린다 (추천이 아닌 "영역 안 인기 음식점 전체")
- 한 번에 최대 12타일. 넘으면 그리지 않고 "확대하세요" 표시
- 상태 줄에 이번 이동의 `X-Cache` 개수(`HIT n / MISS n / BYPASS n`)
- 줌 13 미만이면 타일 호출 없음

### 파일
| 파일 | 내용 |
|---|---|
| `web/index.html` | 레이아웃, Leaflet 로드, `config.js`·`app.js` 로드 |
| `web/app.js` | 지도·로그인·호출·그리기 (DOM 의존) |
| `web/lib.js` | 순수 함수: bbox 문자열, 화면 → 타일 범위, 응답 파싱, 오류 분류 (ES 모듈) |
| `web/lib.test.mjs` | `node --test` 단위 테스트 |
| `web/style.css` | 최소 스타일 |
| `web/docker-entrypoint.d/40-config.sh` | `config.js` 생성 |
| `web/nginx.conf` | `/map/` 정적 서빙, `config.js`는 생성 위치에서 |

## 인수 조건

### 순수 함수 (`docker run --rm -v ./web:/w node:22-alpine node --test /w/lib.test.mjs`)
- [ ] Given Leaflet 경계 (서→동 126.97~126.99, 남→북 37.56~37.57) When bbox 문자열 Then `126.97,37.56,126.99,37.57` (`minLng,minLat,maxLng,maxLat`, 소수 6자리)
- [ ] Given 서울시청 한 점과 줌 16 When 타일 범위 Then (55883, 25378)을 포함
- [ ] Given 줌 12 When 타일 범위 Then 빈 목록 (호출 없음)
- [ ] Given 줌 13에서 13타일을 덮는 화면 Then "too-many" 결과 (호출 없음)
- [ ] Given 줌 15.6 Then 타일 계산은 줌 15 (내림)
- [ ] Given `{code:200,result:{strategy:"als",items:[...]}}` When 파싱 Then 순위가 1부터 붙은 목록과 `als`
- [ ] Given `401` + `GATEWAY_INVALID_TOKEN` When 오류 분류 Then `auth-expired` (토큰을 지우는 분기)
- [ ] Given 502 Kong 기본 형식(`{"message": ...}`) When 오류 분류 Then `upstream` (래퍼가 아니어도 깨지지 않음)

### 서빙 (Docker, `gateway/smoke.sh`에 추가)
- [ ] Given 전체 기동 When `GET :9000/map/` Then `200`, `text/html`, 본문에 `leaflet@1.9.4`
- [ ] Given `VWORLD_API_KEY=test-key` When `GET :9000/map/config.js` Then 본문에 `test-key`
- [ ] Given 키 없음 When `GET :9000/map/config.js` Then `vworldKey: ""`
- [ ] Given `GET :9000/map/../api` 같은 경로 조작 Then 정적 파일 밖을 읽지 않는다 (nginx 기본 정규화, `404` 또는 API 라우팅)
- [ ] Given `GET :9000/` Then 여전히 `404 GATEWAY_NOT_FOUND` (catch-all 유지)
- [ ] Given `git ls-files web` Then `config.js`가 없다

### 브라우저 (수동, 캡처를 PR·README에)
- [ ] Given 비로그인 When 서울시청 줌 15 Then 추천 마커 20개, 상태 줄 `popularity`
- [ ] Given 합성 유저 개발 토큰 붙여넣기 When 같은 화면 Then 상태 줄 `als`, 순서가 비로그인과 다르다
- [ ] Given 상태 줄의 `X-Request-Id` When 대시보드 `요청 id`에 입력 Then gateway·place·recommend 로그가 나온다
- [ ] Given 줌 16에서 지도를 조금 옮겼다 되돌림 Then 두 번째 이동의 타일 `X-Cache`가 대부분 `HIT`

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
| VWorld 키는 기동 시 `config.js`로 주입 | 비밀값 커밋 금지 규칙. gateway 공개키 렌더(`render.sh`)와 같은 방식 | 페이지에서 키 입력 + localStorage: 시연마다 입력. 키 커밋: 규칙 위반 (VWorld 키는 브라우저에 노출되는 클라이언트 키지만 저장소에는 넣지 않는다) |
| 키 없으면 OSM 배경 | 키 없는 환경(테스터, CI)에서도 페이지가 동작 | 배경 없이 마커만: 위치 파악이 어려움 |
| Leaflet | XYZ 기본, 가볍고 CDN 한 줄 | OpenLayers: 기능 대비 무거움. VWorld 자체 JS API: 키 도메인 검사·전역 스크립트 의존 |
| 토큰은 메모리에만 | XSS 시 노출 면을 줄이고, 시연 페이지라 새로고침 로그아웃이 문제 아님 | localStorage: 편하지만 규약상 근거 없이 토큰을 남김 |
| 로그인 폼 + 토큰 붙여넣기 | 새 유저는 항상 인기순이라 개인화 시연에는 합성 유저 토큰이 필요 | 로그인 폼만: `als`를 못 보여 줌 |
| 순수 함수를 `lib.js`로 분리해 `node --test` | DOM 없이 단위 테스트 (팀 규칙: 단위 테스트 위주). Node는 컨테이너로 실행해 설치 불필요 | 테스트 없음: 규칙 위반. Playwright: 범위 초과 |

### 기존 문서와 어긋남
- `gateway-kong.md`: 라우트 `/map` → `web` 추가. "CORS는 지도 페이지 출처가 정해질 때" → 같은 출처로 정해져 CORS를 넣지 않는다
- 기획서 §3 아키텍처·§3.2 리포 구조: `web/` 폴더와 `web` 컨테이너 없음 (추가 필요, 팀장). README 아키텍처의 "지도 클라이언트(VWorld 타일)"와는 맞는다

## 근거가 약한 부분
- VWorld WMTS URL 형식(`{z}/{y}/{x}` 순서)과 키의 서비스 URL 등록(`localhost:9000`)이 필요한지: 구현 시 VWorld 문서로 확인
- OSM 타일 사용 정책은 개발·시연 수준의 소량 사용만 허용한다. 부하 테스트에 쓰지 않는다
- 줌 15 화면에서 추천 후보 500개 상한에 걸리면 화면 가장자리 음식점이 빠질 수 있다 (추천 스펙의 기존 동작)
