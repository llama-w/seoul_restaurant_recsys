# 회원가입, 로그인, 토큰 갱신

- 서비스: auth (`seoul_restaurant_recsys_auth`)
- 관련 일차: 1일차 마무리 (기획서에서는 5일차였으나 앞당김. 2일차 합성 유저가 `auth.users`를 쓰므로 DB 스키마가 먼저 필요하고, 5일차에는 gateway의 JWT 검증 연동만 남긴다)
- 상태: 승인됨

## 목적
이메일/비밀번호로 가입하고 로그인해 JWT(RS256) 액세스 토큰과 리프레시 토큰을 발급한다. 이후 gateway(Kong)가 공개키로 토큰을 검증하고 `X-User-Id`를 내부 서비스에 전달한다.

## 동작
- 가입: 이메일(소문자로 정규화)과 비밀번호를 받아 유저를 만든다. 비밀번호는 argon2로 해시한다
- 로그인: 이메일/비밀번호가 맞으면 액세스 토큰과 리프레시 토큰을 발급한다
- 갱신: 리프레시 토큰으로 새 토큰 쌍을 발급하고 **이전 리프레시 토큰은 폐기(rotation)** 한다
- 액세스 토큰: RS256 JWT, 수명 15분, 클레임 `sub`(유저 id), `iat`, `exp`, `iss`(`tastile-auth`)
- 리프레시 토큰: 추측 불가능한 랜덤 문자열(32바이트, URL-safe). DB에는 SHA-256 해시만 저장하고 수명은 14일
- 합성 유저(`password_hash IS NULL`)는 로그인할 수 없다
- 개인키는 환경변수 `AUTH_JWT_PRIVATE_KEY_PATH`의 PEM 파일에서 읽는다. auth는 개인키만 필요하고 공개키는 gateway가 사용한다. 개발용 키쌍은 스크립트(`scripts/generate_dev_keys.py`)로 `.keys/`에 생성하며 저장소에 커밋하지 않는다
- 요청마다 `X-Request-Id`를 읽거나 생성해 응답 헤더에 싣는다 ([api.md](../convention/api.md))
- `GET /health/live`는 항상 200, `GET /health/ready`는 DB 연결이 되면 200, 아니면 503

## API
응답은 공통 래퍼 `{code, result}`이며 `code`는 HTTP 상태코드와 같은 숫자다. 오류는 `result`에 `{errorCode, message}`를 담는다 ([api.md](../convention/api.md)).

### POST /api/v1/auth/signup
요청: `{"email": "user@example.com", "password": "pass1234word"}`
응답 `201`: `{"code": 201, "result": {"id": 1, "email": "user@example.com"}}`

| 상태 | errorCode | 조건 |
|---|---|---|
| 400 | `AUTH_INVALID_EMAIL` | 이메일 형식이 아님 |
| 400 | `AUTH_INVALID_PASSWORD` | 비밀번호가 8자 미만이거나 128자 초과 |
| 409 | `AUTH_EMAIL_TAKEN` | 이미 가입된 이메일 (대소문자 무시) |

### POST /api/v1/auth/login
요청: `{"email": "...", "password": "..."}`
응답 `200`: `{"code": 200, "result": {"accessToken": "...", "refreshToken": "...", "tokenType": "Bearer", "expiresIn": 900}}`

| 상태 | errorCode | 조건 |
|---|---|---|
| 401 | `AUTH_INVALID_CREDENTIALS` | 이메일 없음, 비밀번호 불일치, 합성 유저. 세 경우의 응답은 구분되지 않는다 |

### POST /api/v1/auth/refresh
요청: `{"refreshToken": "..."}`
응답 `200`: 로그인과 같은 형식의 새 토큰 쌍

| 상태 | errorCode | 조건 |
|---|---|---|
| 401 | `AUTH_INVALID_REFRESH_TOKEN` | 존재하지 않음, 만료, 이미 폐기됨(재사용 포함) |

로그인·갱신 때 그 유저의 만료된 리프레시 토큰 행을 지운다 ([user-onboarding.md](user-onboarding.md)).

### GET /api/v1/auth/me, PATCH /api/v1/auth/me
[user-onboarding.md](user-onboarding.md). gateway 가 토큰을 검증하고 넣는 `X-User-Id`로만 유저를 정한다.
응답 `200`: `{"code": 200, "result": {"id": 1, "nickname": "배고픈 고양이 27"}}`
PATCH 요청: `{"nickname": "새 닉네임"}` (앞뒤 공백 제거·NFC, 2~12자, 한글·영문·숫자·가운데 공백 한 칸). 응답은 GET 과 같다.

| 상태 | errorCode | 조건 |
|---|---|---|
| 400 | `AUTH_INVALID_NICKNAME` | 길이·문자 규칙 위반 (PATCH) |
| 401 | `AUTH_AUTH_REQUIRED` | `X-User-Id`가 없거나 양의 정수가 아님, 그 계정이 없음 |
| 409 | `AUTH_NICKNAME_TAKEN` | 다른 계정이 쓰는 닉네임 (대소문자 무시) |

형식이 잘못된 요청 본문(필드 누락 등)은 `400 AUTH_INVALID_REQUEST`.

### 공통 오류 처리 (전역 핸들러)
모든 오류는 공통 래퍼(`result`에 `{errorCode, message}`)로 응답한다. 위 오류 외에 다음을 추가한다.

| 상태 | errorCode | 조건 |
|---|---|---|
| 404 | `AUTH_NOT_FOUND` | 없는 경로 |
| 405 | `AUTH_METHOD_NOT_ALLOWED` | 허용되지 않는 메서드 |
| 500 | `AUTH_INTERNAL_ERROR` | 예상하지 못한 예외. 원인은 `requestId`와 함께 서버 로그에만 남기고 응답에는 내부 메시지/스택트레이스를 싣지 않는다 |

## 인수 조건
- [ ] Given 유효한 이메일/비밀번호 When 가입하면 Then `201`과 `id`, `email`이 반환되고 비밀번호는 argon2 해시로만 저장된다
- [ ] Given 대문자가 섞인 이메일 When 가입하면 Then 소문자로 정규화되어 저장된다
- [ ] Given 이미 가입된 이메일(대소문자 달라도) When 가입하면 Then `409 AUTH_EMAIL_TAKEN`
- [ ] Given 형식이 잘못된 이메일 When 가입하면 Then `400 AUTH_INVALID_EMAIL`
- [ ] Given 8자 미만 또는 128자 초과 비밀번호 When 가입하면 Then `400 AUTH_INVALID_PASSWORD`
- [ ] Given 가입한 유저 When 올바른 자격으로 로그인하면 Then 토큰 쌍이 발급되고 `expiresIn = 900`이다
- [ ] Given 발급된 액세스 토큰 Then 공개키로 RS256 서명이 검증되고 `sub`가 유저 id, `iss`가 `tastile-auth`, 만료가 15분이다
- [ ] Given 틀린 비밀번호, 없는 이메일, 합성 유저(`password_hash` NULL) When 로그인하면 Then 모두 같은 `401 AUTH_INVALID_CREDENTIALS`
- [ ] Given 유효한 리프레시 토큰 When 갱신하면 Then 새 토큰 쌍이 발급되고 이전 리프레시 토큰은 폐기된다
- [ ] Given 이미 폐기된 리프레시 토큰 When 갱신하면 Then `401 AUTH_INVALID_REFRESH_TOKEN`
- [ ] Given 만료된 리프레시 토큰 When 갱신하면 Then `401 AUTH_INVALID_REFRESH_TOKEN`
- [ ] Given DB에 저장된 리프레시 토큰 Then 원문이 아니라 해시만 저장되어 있다
- [ ] Given 요청 본문이 잘못됨 When 호출하면 Then `400 AUTH_INVALID_REQUEST`
- [ ] (2026-12-11) Given 가입·로그인·갱신의 성공 응답을 받은 클라이언트 When 곧바로 다음 요청을 보내면 Then 앞 요청의 저장이 이미 커밋돼 있다 (커밋 → 응답 순서). 커밋이 실패하면 성공 응답이 나가지 않고 `500 AUTH_INTERNAL_ERROR`다
- [ ] Given 예상하지 못한 예외 When 요청하면 Then `500 AUTH_INTERNAL_ERROR`이고 응답에 내부 정보가 없다
- [ ] Given 없는 경로나 허용되지 않는 메서드 When 요청하면 Then 404/405가 공통 오류 형식으로 응답된다
- [ ] Given `X-Request-Id` 헤더 When 요청하면 Then 응답 헤더에 같은 값이 있다 (없으면 생성)
- [ ] Given 성공과 모든 오류 응답 Then 본문 `code`가 HTTP 상태코드와 같다
- [ ] Given DB가 정상/비정상일 때 When `/health/ready`를 호출하면 Then 각각 200/503이다. `/health/live`는 항상 200

## 구현 범위 (헥사고날, [architecture.md](../convention/architecture.md))
| 계층 | 구성 |
|---|---|
| domain | `User`, 이메일 정규화/검증, 비밀번호 정책 |
| application | port in: `SignupUseCase`, `LoginUseCase`, `RefreshTokenUseCase`. port out: `UserRepositoryPort`, `RefreshTokenRepositoryPort`, `PasswordHasherPort`, `TokenIssuerPort`, `ClockPort`. 서비스 3개 |
| adapter inbound | FastAPI 라우터, 요청/응답 스키마, 예외 → 오류 응답 매핑, `X-Request-Id` 미들웨어, 헬스체크 |
| adapter outbound | SQLAlchemy(async) 저장소, argon2 해셔, PyJWT 발급기, 시스템 시계 |
| 마이그레이션 | Alembic: `users`, `refresh_token` ([db-design.md](../plan/db-design.md)) |
| 조립 | `main.py`가 의존성 주입과 설정(`pydantic-settings`)만 담당 |

테스트 순서: 도메인 단위 → 서비스(fake 포트) → 라우터(fake 포트 주입) → Testcontainers(PostgreSQL) 통합. 통합 테스트는 인수 조건의 저장/해시/만료/rotation을 실제 DB로 검증한다.
의존성 추가: 테스트용 `testcontainers[postgres]`, `pytest-asyncio`. CI(`ci-python`)는 기존 매트릭스를 그대로 쓴다.

## 비범위
- gateway(Kong) JWT 검증 연동 (5일차)
- 로그아웃(2026-12-24 [auth-logout-session.md](auth-logout-session.md)에서 추가), 비밀번호 변경/재설정, 이메일 인증, 소셜 로그인, 계정 잠금, 호출 제한
- 리프레시 토큰 재사용 감지 시 전체 세션 폐기 (지금은 해당 토큰만 거부)
- JWKS 엔드포인트 (gateway 연동 방식을 정할 때 결정)
- 합성 유저 생성 (2일차 생성기가 `auth.users`에 직접 적재)

## 결정 사항 (승인 필요)
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 액세스 15분, 리프레시 14일 | 일반적인 기본값. 짧은 액세스로 유출 영향을 줄임 | 액세스 1시간, 세션 쿠키 |
| 리프레시 토큰은 불투명 랜덤 값 + 해시 저장 | DB 유출 시 토큰 도용 방지, 서버에서 폐기 가능 | 리프레시도 JWT(폐기 불가) |
| 갱신 시 rotation | 탈취된 토큰의 재사용 창을 줄임 | 고정 리프레시 토큰 |
| 로그인 실패 응답 통일 | 이메일 존재 여부 노출 방지 | 사유별 오류 코드 |
| 이메일 소문자 정규화 + 유일성 | 대소문자 다른 중복 가입 방지 | 입력 그대로 저장 |
| 키는 PEM 파일 경로로 주입, 저장소 제외 | 비밀값 커밋 금지 원칙. Kong은 공개키만 사용 | 환경변수에 키 문자열 |
| auth를 1일차로 앞당김 | 2일차 합성 유저가 `auth.users`를 쓰므로 스키마와 마이그레이션이 먼저 필요. 5일차는 gateway 연동에 집중 | 기획서대로 5일차 |

## 열린 질문
- (결정됨) 비밀번호 정책은 길이(8~128자)만 검사한다
- (결정됨) `iss`는 `tastile-auth`로 한다 (gateway 설정을 맞춘다)
