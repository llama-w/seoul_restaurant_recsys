# 운영 서버 k6 측정 (줌별 추천, 리스트, 검색, 사용 흐름)

- 서비스: loadtest (`loadtest/`)
- 상태: **승인됨** (2026-12-27, 승인 항목 1~3)
- 선행: [infra-loadtest-k6.md](infra-loadtest-k6.md) (로컬 compose 측정, `lib/summary.js`), [place-recommend-sample.md](place-recommend-sample.md)

## 외부에 보이는 변경 목록
없음 (측정 도구만 추가).

## 목적
기존 k6는 로컬 compose의 좁은 화면(줌 15) 추천만 쟀다. 그래서 넓은 화면 추천이 2초 걸리는 것을 놓쳤다. 운영 서버(Lightsail 2GB)에서 화면별·기능별 응답 시간을 재고, 결과를 `loadtest/results/`에 남겨 최적화 전/후를 비교한다.

## 동작
### 실행
- `sh loadtest/run-remote.sh <시나리오> <VU> [label]`
- 시나리오: `zoom`, `lists`, `search`, `journey`
- 대상: `BASE_URL`(기본 `https://api.tastile.duckdns.org`). k6는 `grafana/k6:1.8.3` 컨테이너로 돌린다 (호스트 설치 없음)
- **읽기(GET)만 보낸다.** 좋아요·신고·리뷰 같은 쓰기 요청은 넣지 않는다. 로그인 토큰도 쓰지 않는다 (비로그인 화면)
- 운영 서버 보호: VU는 1~20만 받는다. 그 밖이면 종료 코드 2
- 결과: `loadtest/results/<testid>.json` (`testid` = `remote-<시나리오>[-label]-MMDD-HHMM`). 요약 형식은 기존 `lib/summary.js`를 쓴다

### 시나리오
| 이름 | 요청 | 구간 |
|---|---|---|
| `zoom` | `GET /places/recommend?bbox=…&limit=200`. 줌 15(가로 0.02°), 13(0.08°), 11(0.32°) 화면을 20개 중심점에서 고른다 | 줌마다 VU 고정 40초, 차례로 |
| `lists` | `GET /places/public-lists?sort=popular|recent` → 다음 페이지(`nextCursor`) → 리스트 하나 상세 | VU 고정 60초 |
| `search` | `GET /places/search?q=<키워드>`. 키워드 10개(카페, 국밥, 파스타 등) | VU 고정 60초 |
| `journey` | 추천(줌 15) → 가게 상세 → 공개 리스트 → 리스트 상세 → 주인 프로필. 단계 사이 1~3초 쉰다 | VU 고정 60초 |

- 화면 중심점과 난수는 기존 `lib/screens.js`(`CENTERS`, `rng`)를 쓴다. VU마다 시드가 달라도 실행마다 같은 순서다
- 줌별 화면 크기는 순수 함수 `screenBboxAt(random, zoom)`이 정한다. 줌 11 화면은 서울 경계(`SEOUL`) 안으로 자른다
- 응답 검사: 상태 200, 본문 `code` 200

### 서버 재시작 직후 (수동)
- 배포로 place가 재시작한 뒤 첫 추천 요청 5개의 시간을 `curl`로 재고 결과 문서에 적는다

### 운영 한계 측정 (승인 항목 2, 이번 범위 밖)
- `journey`를 VU 5·10·20으로 2분씩 차례로 돌린다. 실행 시각은 사용자와 따로 정한다

## 측정 기록
### 지도 추천 표본 계산 전/후 (zoom, VU 3, 같은 시드)
| 화면 | 전 p50 | 후 p50 | 전 p95 | 후 p95 | 결과 파일 |
|---|---|---|---|---|---|
| 줌 15 | 65 ms | 74 ms | 151 ms | 180 ms | `remote-zoom-before-1227-1925`, `remote-zoom-after-1227-1939` |
| 줌 13 | 479 ms | 392 ms | 898 ms | 808 ms | 같음 |
| 줌 11 | 6,013 ms | 1,855 ms | 7,529 ms | 2,744 ms | 같음 |

- 후에도 줌 11 한 요청이 서버에서 0.6~0.8초다. 운영 DB에서 같은 쿼리의 실행 계획을 보니 JIT 컴파일이 1,056ms 중 479ms였다 (JIT 끄면 142ms). 다음 수정에서 place 연결의 JIT를 끈다
- JIT 끈 뒤 (`remote-zoom-jit-off-1227-2031`): 줌 15 p50 76ms, 줌 13 360ms, 줌 11 **380ms** (p95 956ms). 줌 11 한 요청 0.17~0.19초

### 2자 검색어 인덱스 전/후 (search, VU 3)
| 값 | 전 | 후 |
|---|---|---|
| 요청 수 (60초) | 282 | 3,720 |
| p50 / p95 | 220 / 1,662 ms | 31 / 110 ms |
| "국밥" 서버 처리 | 0.8~1.4 s | 9~10 ms |

결과 파일: `remote-search-before-1227-1956`, `remote-search-after-1227-2045`

## 결정 사항
| 항목 | 추천 | 버린 대안 |
|---|---|---|
| 대상 | 운영 서버, 읽기만 | 로컬 compose: 운영(2GB, 원격 DB 캐시 상태)과 수치가 다르다 |
| 실행기 | 새 `run-remote.sh` | 기존 `run.sh` 확장: 로컬 전용 조건(토큰 발급, Redis 정리, compose exec)이 섞인다 |
| 부하 크기 | VU 1~20, 시나리오당 2분 안팎 | 큰 VU: 2GB 서버가 실제 사용자에게 느려진다 |
| 측정 결과 저장 | Prometheus 없이 JSON만 | 운영 Prometheus 원격 쓰기: 운영에는 관측 스택이 없다 |

## 인수 조건
1. Given 줌 15·13·11, When `screenBboxAt`, Then 가로 폭이 0.02°·0.08°·0.32°이고 세로는 가로의 0.6배다 (서울 경계로 자르기 전)
2. Given 줌 11 화면이 서울 밖으로 나감, Then 서울 경계 안으로 잘린다
3. Given 같은 시드, Then `screenBboxAt` 결과가 같다
4. Given 지원하지 않는 줌(예 12), Then 오류를 던진다
5. Given `run-remote.sh`에 시나리오가 없거나 다름, Then 종료 코드 2
6. Given VU가 0, 21, 숫자가 아님, Then 종료 코드 2
7. Given 시나리오 스크립트들, Then `http.get` 외의 HTTP 메서드(post, put, del, patch, request)를 쓰지 않는다 (정적 검사)
8. Given `zoom` 결과 JSON, Then 줌 15·13·11 각각의 p50·p95·실패율이 있다
9. 운영 실행: 배포 뒤 `zoom` 3 VU 결과를 `loadtest/results/`에 남기고, 배포 전 `curl` 측정과 비교한다
