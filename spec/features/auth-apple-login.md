# auth·앱: Apple로 로그인과 앱 안 계정 삭제

- 서비스: auth, contracts, front (gateway 변경 없음: `/api/v1/auth/*`는 이미 공개 경로이고 `/api/v1/auth/me`만 JWT를 확인한다)
- 상태: **승인됨** (2026-12-26. 스펙 본문, 결정 1~7, 인수 조건 21개)
- 사용자 요청 (2026-12-26): "애플 로그인 붙여줘야 애플에 출시할 수 있는 거 아님?", "유료 계정은 만들 거라 걱정 ㄴ"
- 근거: App Store 심사 지침 4.8(제3자 로그인이 있으면 같은 수준의 개인정보 보호 로그인 제공), 5.1.1(v)(계정을 만들 수 있으면 앱 안에서 삭제). 앱에 카카오 로그인이 있어 4.8에 해당한다. [app-store-release-roadmap.md](../plan/app-store-release-roadmap.md)의 "이메일 로그인만이라 해당 없음"은 카카오 로그인(2026-12-11) 뒤로 맞지 않는다. 이 스펙이 그 줄을 대신한다.
- 관련: [auth-kakao-login.md](auth-kakao-login.md), [auth-account-deletion.md](auth-account-deletion.md) (서버 탈퇴는 이미 있다. 앱 화면만 없다)

## 외부에 보이는 변경 목록
| 종류 | 내용 |
|---|---|
| 새 엔드포인트 | `POST /api/v1/auth/apple/token` (공개) |
| 바뀐 엔드포인트 | `DELETE /api/v1/auth/me`: 선택 요청 본문 `{"appleAuthorizationCode": "..."}`를 받는다. 본문 없는 기존 호출은 이메일·카카오 유저에게 그대로 된다 |
| 새 에러 코드 | `401 AUTH_APPLE_INVALID_TOKEN`, `503 AUTH_APPLE_UNAVAILABLE`, `400 AUTH_APPLE_REAUTH_REQUIRED`, `400 AUTH_APPLE_INVALID_CODE` |
| 응답 필드 | 없음 (토큰 응답은 기존 로그인과 같은 모양) |
| 계약 | `contracts/openapi/auth.yml`을 새로 만든다. 지금 auth의 공개 API 계약 파일이 없어서, 이번에 Apple과 `DELETE /me` 두 개만 적는다 |

## 목적
1. App Store 심사를 통과하도록 "Apple로 계속하기"를 카카오 로그인 옆에 둔다.
2. 앱 안에서 계정을 지울 수 있게 한다. Apple 유저는 지울 때 Apple 토큰도 취소한다(Apple 요구).

## 흐름: 로그인 (앱이 Apple 창을 띄우고, 서버가 토큰을 검증)
1. 앱이 무작위 `nonce`를 만든다. SHA-256 해시를 Apple 로그인 요청에 넣는다. 이름·이메일은 요청하지 않는다(`requestedScopes` 비움).
2. Apple 창이 뜬다. 성공하면 앱이 `identityToken`(JWT)을 받는다.
3. 앱이 `POST /api/v1/auth/apple/token {identityToken, nonce}`를 부른다. `nonce`는 해시 전 원문이다.
4. auth가 토큰을 검증한다.
   - 서명: Apple 공개키(`https://appleid.apple.com/auth/keys`). 키는 1시간 메모리에 둔다. 모르는 `kid`면 한 번 다시 받는다.
   - `iss = https://appleid.apple.com`, `aud = AUTH_APPLE_BUNDLE_ID`, `exp`가 지나지 않음, `nonce` 클레임 = `sha256(nonce)` 16진수
5. `sub`로 `user_identity(provider=apple)`를 찾는다. 처음이면 유저를 만든다. 닉네임은 카카오와 같은 자동 닉네임 규칙을 쓴다.
6. 기존 로그인과 같은 토큰 응답을 돌려준다.

## 흐름: 계정 삭제
1. 프로필 시트 맨 아래 `계정 삭제`(빨간 글씨)를 누른다.
2. 확인 창: "계정을 삭제하면 일기, 맛집 리스트, 즐겨찾기가 모두 지워지고 되돌릴 수 없어요." 버튼 `삭제`(빨강), `취소`.
3. Apple로 로그인한 유저면 Apple 창을 한 번 더 띄운다. 앱이 새 `authorizationCode`를 받는다. 취소하면 삭제하지 않는다.
4. 앱이 `DELETE /api/v1/auth/me`를 부른다. Apple 유저는 본문에 `appleAuthorizationCode`를 넣는다.
5. auth가 Apple 유저면 Apple 토큰을 취소한다.
   1. code를 `https://appleid.apple.com/auth/token`(grant `authorization_code`)에서 refresh token으로 바꾼다.
   2. 그 refresh token을 `https://appleid.apple.com/auth/revoke`로 취소한다.
   3. 이어서 기존 탈퇴(auth-account-deletion.md)를 그대로 한다.
6. 앱은 토큰을 지운다. 맛집 리스트 탭(로그아웃 상태)으로 돌아가고 "계정을 삭제했어요"를 띄운다.

Apple 요청은 `client_secret`이 필요하다. auth가 Apple 개인키(.p8)로 ES256 JWT를 만들어 쓴다 (`iss`=팀 ID, `sub`=번들 ID, `aud`=`https://appleid.apple.com`, 5분 유효).

## API
| 메서드 | 경로 | 인증 | 성공 | 실패 |
|---|---|---|---|---|
| POST | `/api/v1/auth/apple/token` | 없음 | `200` 기존 토큰 응답 | `401 AUTH_APPLE_INVALID_TOKEN`(서명·iss·aud·exp·nonce 중 하나라도 틀림, 본문 형식 틀림 포함), `503 AUTH_APPLE_UNAVAILABLE`(Apple 공개키를 5초 안에 못 받음) |
| DELETE | `/api/v1/auth/me` | 필수 | `200` 기존과 같음 | 기존 `401 AUTH_AUTH_REQUIRED`. Apple 유저가 본문 없이 부르면 `400 AUTH_APPLE_REAUTH_REQUIRED`. code 교환을 Apple이 거절하면(`invalid_grant`) `400 AUTH_APPLE_INVALID_CODE`이고 지우지 않는다 |

- Apple이 5초 안에 답하지 않거나 5xx면 취소를 건너뛰고 탈퇴는 한다. WARN 로그 `apple revoke skipped`(`reason=unavailable`)를 남긴다. 탈퇴가 Apple 장애에 막히면 안 된다.
- Apple 키 설정이 비어 있으면(유료 가입 전) 로그인은 `503 AUTH_APPLE_UNAVAILABLE`이다. 삭제는 취소를 건너뛰고(`reason=not-configured`) 탈퇴한다.

## 데이터
- 새 테이블 없음. `user_identity`에 `provider=apple`, `provider_user_id=sub`가 들어간다.
- Apple refresh token은 저장하지 않는다. 삭제할 때 받은 code로 바로 바꿔 취소하고 버린다.
- Apple이 이름·이메일을 주더라도 저장하지 않는다 (카카오와 같은 익명 방향).

## 설정 (값은 사용자가 `.env.dev`에 직접 넣음, 커밋 금지)
| 이름 | 값 |
|---|---|
| `APPLE_BUNDLE_ID` | 기본 `com.llamaw.tastile` |
| `APPLE_TEAM_ID` | Apple Developer 팀 ID |
| `APPLE_KEY_ID` | Sign in with Apple 키 ID |
| `APPLE_PRIVATE_KEY` | .p8 파일 내용 (한 줄, `\n` 이스케이프) |

`.env.example`에는 이름만 추가한다. compose의 auth에 `AUTH_` 접두사로 넘긴다. 값이 비어도 auth는 정상으로 뜬다.

## iOS
- 로그인 화면: Apple 기본 버튼(`SignInWithAppleButton`, 검은색)을 카카오 버튼 위에 같은 크기로 둔다. Apple 디자인 지침이 다른 로그인 버튼보다 작거나 아래 묻히는 것을 막는다.
- 성공하면 카카오와 같이 화면을 닫고 추천을 다시 부른다. 취소는 조용히 로그인 화면에 머문다. 실패는 "Apple 로그인에 실패했어요. 다시 시도해 주세요".
- 프로필에는 이메일 대신 "Apple 계정으로 로그인됨"을 쓴다. 저장소(Keychain)에 로그인 방식을 `email`, `kakao`, `apple` 중 하나로 둔다. 지금의 카카오 여부 값은 이 값으로 옮긴다.
- **Apple 로그인 기능 스위치:** Apple 로그인 권한(entitlement)은 유료 계정에서만 서명된다. 무료 계정으로 폰에 설치하는 빌드가 깨지지 않게 xcconfig 값 `APPLE_SIGN_IN = YES`일 때만 권한 파일을 붙이고 버튼을 보인다. 기본은 `NO`. 유료 가입 뒤 `Secrets.xcconfig`에서 켠다.
- 계정 삭제는 로그인 방식과 상관없이 모든 유저에게 보인다. 스위치가 꺼져 있어도 보인다.
- Core에는 Apple 창을 띄우는 일을 포트(`AppleCredentialProvider`) 뒤에 둔다. 테스트는 가짜 구현을 쓴다. 앱 어댑터가 `AuthenticationServices`를 쓴다.

## 인수 조건
auth (가짜 Apple 서버와 테스트용 키 쌍으로 한다. 실제 Apple을 부르지 않는다)
1. Given 처음 보는 `sub`의 올바른 identityToken과 nonce, When `POST /apple/token`, Then `users`·`user_identity`가 한 행씩 생기고(`provider=apple`) 액세스 토큰의 `sub`가 그 유저 id다.
2. Given 이미 로그인한 `sub`, When 다시 부르면, Then 같은 유저 id이고 행이 늘지 않는다. 동시에 두 번 와도 유저는 1명이다.
3. Given 서명이 다른 키, `iss`가 다름, `aud`가 다른 번들, `exp`가 지남, nonce 해시가 다름 중 하나, When 부르면, Then 모두 `401 AUTH_APPLE_INVALID_TOKEN`이고 유저가 생기지 않는다.
4. Given 캐시에 없는 `kid`, When 부르면, Then 공개키를 한 번 다시 받아 검증한다. 다시 받아도 없으면 `401 AUTH_APPLE_INVALID_TOKEN`.
5. Given Apple 공개키 서버가 5초 안에 답하지 않음, When 부르면, Then `503 AUTH_APPLE_UNAVAILABLE`.
6. Given 토큰에 이메일·이름 클레임이 있어도, When 로그인하면, Then DB·로그·응답 어디에도 남지 않는다.
7. Given Apple 유저, When 본문 없이 `DELETE /me`, Then `400 AUTH_APPLE_REAUTH_REQUIRED`이고 유저가 남아 있다.
8. Given Apple 유저와 올바른 code, When `DELETE /me`, Then Apple token 교환과 revoke가 차례로 한 번씩 불리고 기존 탈퇴가 일어난다(유저 행 없음, 아웃박스 1행).
9. Given Apple이 code 교환에 `invalid_grant`, When `DELETE /me`, Then `400 AUTH_APPLE_INVALID_CODE`이고 유저가 남아 있다.
10. Given Apple이 5xx나 5초 초과, When `DELETE /me`, Then 탈퇴는 되고 WARN `apple revoke skipped`(`reason=unavailable`)가 남는다.
11. Given Apple 키 설정이 비어 있음, When auth를 띄우면, Then `/health/ready`, 이메일·카카오 로그인은 정상이다. `POST /apple/token`만 `503`이고, Apple 유저 삭제는 취소를 건너뛰고 된다.
12. Given 이메일·카카오 유저, When 본문 없이 `DELETE /me`, Then 기존과 같이 된다(Apple을 부르지 않는다).
13. Given 모든 로그와 응답, Then identityToken·code·refresh token·client_secret·개인키 원문이 없다.

iOS (Core 단위 테스트와 StubServer UI 테스트)
14. Given 가짜 Apple 제공자가 토큰을 돌려줌, When Apple 로그인, Then Core가 원문 nonce와 토큰으로 `/apple/token`을 부르고, 그 nonce의 SHA-256을 Apple 요청에 넣었고, 로그인 방식이 `apple`로 저장된다.
15. Given 가짜 Apple 제공자가 취소, When Apple 로그인, Then 서버를 부르지 않고 오류 문구도 없다.
16. Given `APPLE_SIGN_IN = NO`, When 로그인 화면을 연다, Then Apple 버튼이 없다. `YES`면 카카오 버튼 위에 있다.
17. Given 이메일 유저, When 프로필 > `계정 삭제` > `삭제`, Then 본문 없는 `DELETE /me`가 한 번 불리고, 로그아웃 상태로 맛집 리스트 탭에 "계정을 삭제했어요"가 보인다.
18. Given 확인 창에서 `취소`, Then 서버를 부르지 않는다.
19. Given Apple 유저, When 삭제, Then Apple 창(가짜)을 다시 띄우고 받은 code를 본문에 넣어 부른다. Apple 창을 취소하면 서버를 부르지 않는다.
20. Given 서버가 삭제에 실패(5xx·네트워크), When 삭제, Then 토큰을 지우지 않고 "계정을 삭제하지 못했어요. 다시 시도해 주세요"를 띄운다.
21. 수동(유료 계정 필요): 실기기에서 Apple 로그인 → 일기 1편 → 계정 삭제 → 설정 > Apple ID > 암호 및 보안 > Apple로 로그인 목록에서 앱이 사라진다.

## 비범위
- 웹 지도 페이지의 Apple 버튼, Android
- 이메일·카카오 계정과 Apple 계정 연결 (이메일 숨김 주소로 합칠 수 없다. 카카오 결정 3과 같다)
- Apple 서버 알림(계정 삭제·이메일 변경 웹훅)
- 카카오 연결 해제(카카오는 탈퇴 때 해제를 요구하지 않는다)

## 결정 사항 (승인됨)
| # | 결정 (추천) | 이유 | 버린 대안 |
|---|---|---|---|
| 1 | 앱이 Apple 창을 띄우고(네이티브) 서버는 identityToken만 검증한다 | iOS 기본 기능이라 SDK가 없고 키가 앱에 들어가지 않는다. 카카오처럼 웹 창을 띄울 이유가 없다 | 카카오식 서버 리다이렉트 웹 로그인 |
| 2 | 이름·이메일을 요청하지 않는다 | 익명 방향(카카오 결정 2)과 같고, 심사에서 "이름과 이메일만" 조건을 넉넉히 맞춘다 | 이메일 요청 (숨김 주소라 쓸모가 적다) |
| 3 | 삭제할 때 Apple 창을 다시 띄워 받은 code로 취소한다. Apple refresh token을 저장하지 않는다 | 비밀 토큰을 DB에 두지 않는다. 삭제는 드문 일이라 한 번 더 누르는 부담이 작다 | 로그인 때 code를 바꿔 refresh token을 암호화해 저장 |
| 4 | Apple 장애·설정 없음이면 취소를 건너뛰고 탈퇴는 한다. code 거절이면 탈퇴하지 않는다 | 탈퇴는 사용자 권리라 외부 장애에 막히면 안 된다. 거절은 앱이 다시 받으면 된다 | Apple 실패면 탈퇴도 실패 |
| 5 | `DELETE /me`에 선택 본문을 더한다 | 한 번 호출로 취소와 탈퇴가 같이 된다. 기존 호출은 그대로다 | 취소 전용 엔드포인트를 따로 두고 두 번 부름 (중간 실패 시 반쯤 지워짐) |
| 6 | xcconfig 스위치 `APPLE_SIGN_IN`, 기본 `NO` | 무료 계정 서명으로 폰 설치가 계속 된다 | 권한을 늘 붙임 (유료 가입 전까지 실기기 빌드 실패) |
| 7 | 공개 API 계약 `contracts/openapi/auth.yml`을 새로 만들고 이번 두 경로만 적는다 | 저장소 규칙 7(계약 먼저). 나머지 auth 경로는 이번 범위가 아니다 | 계약 없이 스펙에만 적기 |
