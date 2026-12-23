# 서버 로그아웃 (리프레시 토큰 폐기)

- 서비스: auth, contracts (gateway 설정 변경 없음)
- 상태: **초안** (2026-12-24, 승인 대기). `(추정)`은 로드맵이나 기존 스펙에 근거가 없어 새로 정한 것
- 근거: [app-store-release-roadmap.md](../plan/app-store-release-roadmap.md) R1 "로그아웃"
- 관련: [auth-signup-login.md](auth-signup-login.md), [auth-account-deletion.md](auth-account-deletion.md)

## 목적
지금 앱의 로그아웃은 기기의 토큰만 지운다. 새어 나간 리프레시 토큰은 최대 14일 동안 계속 쓸 수 있으므로 서버에서도 폐기한다.

## 동작
1. 앱이 리프레시 토큰을 보내면 그 토큰의 `revoked_at`을 채운다. 행은 지금처럼 만료 뒤 다음 로그인·갱신 때 지워진다.
2. 폐기된 토큰으로 갱신하면 `401 AUTH_INVALID_REFRESH_TOKEN`이다 (이미 있는 규칙을 그대로 탄다).
3. 그 기기만 로그아웃된다. 리프레시 토큰이 기기마다 따로라 다른 기기의 토큰은 그대로다.
4. 액세스 토큰은 요구하지 않는다. 만료된 뒤에도 로그아웃할 수 있어야 하기 때문이다. `(추정)`
5. 없는 토큰, 만료된 토큰, 이미 폐기된 토큰도 `200`이다. 다시 눌러도 결과가 같고, 토큰이 있는지 알려 주지 않는다. `(추정)`
6. 이미 발급된 액세스 토큰은 최대 15분 더 유효하다. gateway는 서명과 만료만 본다.

## API
| 메서드 | 경로 | 로그인 | 요청 | 응답 |
|---|---|---|---|---|
| POST | `/api/v1/auth/logout` | 필요 없음 | `{"refreshToken": "..."}` | `200 {"code":200,"result":{"loggedOut":true}}` |

- `refreshToken`이 없거나 형식이 다르면 `400 AUTH_INVALID_REQUEST`

## 인수 조건
- [ ] Given 로그인한 유저 When 로그아웃하고 같은 리프레시 토큰으로 갱신 Then `401 AUTH_INVALID_REFRESH_TOKEN`
- [ ] Given 같은 유저가 두 번 로그인(기기 2대) When 한쪽만 로그아웃 Then 다른 쪽 갱신은 200
- [ ] Given 없는·만료된·이미 폐기된 토큰 When 로그아웃 Then 200이고 이미 있던 `revoked_at`은 바뀌지 않는다
- [ ] Given `refreshToken` 없음 Then `400 AUTH_INVALID_REQUEST`
- [ ] Given gateway When `Authorization` 없이 로그아웃 Then 200 (`gateway/smoke.sh`)

## 비범위
- 리프레시 재사용 감지(폐기된 토큰이 다시 오면 전체 폐기). R1의 별도 항목이다
- 모든 기기에서 로그아웃, 액세스 토큰 즉시 차단
- iOS 앱에서 이 API를 부르는 일 (후속 작업)
