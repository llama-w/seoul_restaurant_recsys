# auth: 카카오 로그인

상태: 승인 (2026-12-11, 결정 1~3). 승인과 함께 "거의 익명 서비스로 취급하고 싶다"고 하여 닉네임도 받지 않도록 줄였다. 사용자 요청: "카카오 로그인 붙여주고, 시크릿은 내가 따로 넣을게".

## 목적
iOS 앱에서 카카오 계정으로 로그인한다. 처음이면 회원이 자동으로 만들어진다. 유저별로 어느 회사 로그인을 썼는지 남긴다.

## 흐름 (서버가 카카오와 통신, 앱에는 SDK·키를 넣지 않음)
1. 앱이 임의의 `verifier`를 만들고 `challenge = BASE64URL(SHA256(verifier))`로 로그인 창(`ASWebAuthenticationSession`, 콜백 스킴 `tastile`)에서 `GET /api/v1/auth/kakao/start?challenge=...`를 연다
2. auth가 일회용 `state`를 저장하고 카카오 동의 화면으로 302
3. 카카오가 `GET /api/v1/auth/kakao/callback?code&state`로 돌려보낸다. auth가 시크릿으로 토큰을 교환하고 `/v2/user/me`에서 회원번호만 읽어(닉네임·이메일은 읽지도 저장하지도 않는다) 회원을 찾거나 만든다
4. auth가 일회용 `loginCode`(60초)를 붙여 `tastile://auth/kakao?code=...`로 302. 취소·실패는 `tastile://auth/kakao?error=<errorCode>`
5. 앱이 `POST /api/v1/auth/kakao/token {code, verifier}`로 Tastile 토큰을 받는다

`verifier`가 있어야 5가 되므로 다른 앱이 `tastile://` 주소를 가로채거나 남의 로그인을 심을 수 없다. 카카오 토큰은 저장하지 않고 버린다.

## API
| 메서드 | 경로 | 성공 | 오류 |
|---|---|---|---|
| GET | `/api/v1/auth/kakao/start` | 302 카카오 | `400 AUTH_INVALID_REQUEST`(challenge 형식), `503 AUTH_KAKAO_NOT_CONFIGURED`(키 없음) |
| GET | `/api/v1/auth/kakao/callback` | 302 앱 | state가 없음·만료·재사용: `400 AUTH_KAKAO_INVALID_STATE`. 그 밖은 앱으로 302 + `AUTH_KAKAO_CANCELLED` 또는 `AUTH_KAKAO_FAILED` |
| POST | `/api/v1/auth/kakao/token` | 200 기존 토큰 응답과 같은 모양 | `401 AUTH_KAKAO_INVALID_CODE`(틀림·만료·재사용·verifier 불일치) |

## 데이터 (auth DB, Alembic)
- `users.email`: NULL 허용으로 변경 (카카오에서 이메일을 받지 않음).
- `user_identity`: `id`, `user_id` FK(CASCADE), `provider`, `provider_user_id`, `created_at`. `(provider, provider_user_id)` 유일
- `oauth_attempt`: `state_hash` PK, `challenge`, `login_code_hash` NULL 유일, `user_id` NULL FK(CASCADE), `expires_at`. 원문 대신 해시만 저장. start 때 만료된 행을 지운다 (start 후 10분, loginCode 발급 후 60초)

## 설정 (값은 사용자가 `.env.dev`에 직접 넣음, 커밋 금지)
| 이름 | 값 |
|---|---|
| `KAKAO_REST_API_KEY` | 카카오 REST API 키 |
| `KAKAO_CLIENT_SECRET` | 카카오 클라이언트 시크릿 |
| `KAKAO_REDIRECT_URI` | 기본 `http://localhost:9000/api/v1/auth/kakao/callback` |

`.env.example`에는 이름만 추가하고, compose의 auth에 `AUTH_` 접두사로 넘긴다. 키가 비어도 auth는 정상 기동한다.

## iOS
- 로그인 화면에 "카카오로 시작하기" 버튼. 성공하면 지도로 돌아가고 추천을 다시 부른다. 취소는 조용히 로그인 화면으로, 실패는 "카카오 로그인에 실패했어요. 다시 시도해 주세요"
- 내 정보에는 이메일 대신 "카카오 계정으로 로그인됨" 표시

## 인수 조건
- [ ] Given 처음 보는 카카오 회원번호 When 로그인하면 Then `users`·`user_identity`가 한 행씩 생기고(`provider=kakao`) 발급된 액세스 토큰의 `sub`가 그 유저 id다
- [ ] Given 이미 로그인한 적 있는 회원번호 When 다시 로그인하면 Then 같은 유저 id이고 행이 늘지 않는다. 동시에 두 번 들어와도 유저는 1명이다
- [ ] Given 카카오 응답에 닉네임·이메일이 있어도 When 로그인하면 Then DB·로그·응답 어디에도 남지 않는다. 동의 항목이 하나도 없어도 로그인은 성공한다
- [ ] Given state 없음·만료·재사용 When callback을 부르면 Then `400 AUTH_KAKAO_INVALID_STATE`이고 카카오를 호출하지 않는다
- [ ] Given 카카오가 `error=access_denied` When callback이 오면 Then 앱으로 `AUTH_KAKAO_CANCELLED`
- [ ] Given 카카오 오류·타임아웃(5초)·이상한 응답 When callback이 오면 Then 앱으로 `AUTH_KAKAO_FAILED`, 유저는 생기지 않는다
- [ ] Given loginCode의 틀림·60초 경과·재사용·verifier 불일치 When token을 부르면 Then 모두 같은 `401 AUTH_KAKAO_INVALID_CODE`
- [ ] Given 키가 비어 있음 When auth를 띄우면 Then `/health/ready`와 이메일 로그인은 정상이고 start만 `503`이다
- [ ] Given 카카오 유저(비밀번호 없음) When 이메일 로그인을 시도하면 Then 기존처럼 `401`
- [ ] Given 모든 로그와 응답 Then 시크릿·카카오 code·토큰·state·loginCode 원문이 없다
- [ ] Given 기존 데이터 When 마이그레이션하면 Then 기존 유저와 이메일 가입·로그인·갱신이 그대로다
- [ ] 수동(사용자 키 필요): 시뮬레이터에서 카카오 로그인 → 개인화 탭 동작 → 로그아웃 → 재로그인 시 같은 유저

자동 테스트는 가짜 카카오 서버로 하고 실제 카카오를 호출하지 않는다.

## 비범위
웹 지도 페이지의 카카오 버튼, 구글·Apple 로그인, 기존 이메일 계정과 카카오 계정 연결, 카카오 연결 해제·회원 탈퇴, 카카오톡 앱으로 바로 로그인(네이티브 SDK), 실기기·운영 주소

## 결정 사항 (승인됨)
| # | 결정 | 이유 | 버린 대안 |
|---|---|---|---|
| 1 | 서버가 카카오와 통신하는 웹 로그인 창 방식 | 시크릿이 앱에 들어가지 않고 SDK가 필요 없음 | 카카오 iOS SDK (카카오톡 앱으로 바로 로그인되지만 실기기에서만 의미 있음) |
| 2 | 이메일도 닉네임도 받지 않고 회원번호만 받음. `users.email`은 NULL 허용 | 이메일 동의는 카카오 비즈 앱 전환·심사가 필요할 수 있고, 익명 서비스 방향(2026-12-11)과 맞음 | 이메일 필수 동의 |
| 3 | 이메일 계정과 카카오 계정은 별개 회원 | 확인되지 않은 이메일로 합치면 계정 탈취 위험 | 같은 이메일 자동 합치기 |
