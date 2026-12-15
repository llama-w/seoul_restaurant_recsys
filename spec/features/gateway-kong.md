# gateway (Kong): 라우팅과 JWT 검증

- 서비스: gateway (`gateway/`), auth(개발용 토큰 스크립트만), infra(compose), Bruno
- 관련 일차: 5일차
- 상태: 승인 (2026-11-15)
- 선행: [auth-signup-login.md](auth-signup-login.md) (RS256, `iss=tastile-auth`, `sub`=유저 id, 15분), [place-recommend.md](place-recommend.md), [infra-compose-fullstack.md](infra-compose-fullstack.md)

## 목적
클라이언트가 gateway 한 곳으로만 들어오고, gateway가 액세스 토큰(JWT, RS256)을 공개키로 검증해 `X-User-Id`를 내부 서비스에 넣는다. 5일차 완료 기준 "로그인 후 토큰으로 추천 호출".

## 문서와의 충돌 (먼저 읽을 것)
| 항목 | 기존 문서 | 이 스펙 | 처리 |
|---|---|---|---|
| 오류 응답 형식 | `api.md`: 헬스 제외 모든 응답은 `{code, result}` 봉투 | gateway가 직접 만드는 401/404는 봉투로 맞춘다. **Kong 내부 오류(업스트림 다운 502/503 등)는 Kong 기본 형식 `{"message": ...}`** 그대로 둔다 | Kong OSS 오류 템플릿은 메시지 자리표시자 하나뿐이라 `code`를 상태별로 넣을 수 없다. 승인 질문 3번 |
| auth 비범위 "JWKS 엔드포인트" | gateway 연동 때 결정 | 만들지 않는다 | Kong OSS `jwt` 플러그인은 JWKS를 읽지 못한다(JWKS는 Enterprise `openid-connect`). 공개키 PEM을 설정에 넣는다 |
| 합성 유저 로그인 불가 | auth 스펙: `password_hash IS NULL`은 로그인 불가 | 그대로 둔다. 대신 **개발용 토큰 발급 스크립트**로 합성 유저 토큰을 만든다 | 가입한 실제 유저는 이벤트가 없어 항상 `popularity`다. `als`를 gateway 경유로 확인하려면 학습된 유저의 토큰이 필요하다. 승인 질문 1번 |

## 동작

### 배포 방식
- Kong OSS, **DB-less 선언형** (`KONG_DATABASE=off`). 설정 정본은 `gateway/kong.yml.tmpl` (커밋)
- 이미지 `kong:3.9.1` 고정 (구현 첫 단계에서 `docker pull`로 태그 존재 확인. 확신 약함)
- Admin API는 노출하지 않는다 (`KONG_ADMIN_LISTEN=off`). DB-less라 런타임 변경 경로가 없다
- 상태 확인용 Status API만 컨테이너 안에서 연다 (`KONG_STATUS_LISTEN=0.0.0.0:8100`, 호스트 미노출). compose healthcheck는 `kong health`

### 공개키 주입
- 개발 키쌍은 지금처럼 auth의 `scripts/generate_dev_keys.py`가 `seoul_restaurant_recsys_auth/.keys/`에 만든다 (gitignore). 개발자마다 키가 다르므로 공개키를 저장소에 커밋할 수 없다
- `kong.yml.tmpl`의 `rsa_public_key` 자리에 자리표시자를 두고, gateway 컨테이너 시작 시 `gateway/render.sh`가 마운트된 `public.pem`을 들여쓰기해 끼운 `/tmp/kong.yml`을 만든 뒤 Kong을 띄운다 (compose `entrypoint`로 실행. 생성 파일은 컨테이너 안에만 있다)
- 마운트: 공개키 `./seoul_restaurant_recsys_auth/.keys/public.pem` → `/keys/public.pem`(읽기 전용, 긴 문법), `./gateway:/gateway:ro`. 개인키는 gateway에 마운트하지 않는다
- 공개키 마운트는 compose 긴 문법(`type: bind`, `read_only: true`, `bind.create_host_path: false`)으로 쓴다. 단축 문법은 파일이 없을 때 호스트에 `public.pem/` 빈 디렉터리를 만들어 이후 `generate_dev_keys`가 실패한다 (2026-11-15 구현 중 추가)
- `public.pem`이 없으면 compose가 마운트 단계에서 실패해 gateway가 기동하지 않는다. 파일은 있는데 비어 있으면 render가 "auth `generate_dev_keys` 먼저" 안내와 함께 실패한다
- 키 회전: 키쌍을 다시 만들고 auth와 gateway를 재시작한다 (`kid` 기반 다중 키 공존은 비범위)

### 라우트
| 이름 | 경로(prefix, `strip_path: false`) | upstream | 인증 |
|---|---|---|---|
| `auth` | `/api/v1/auth` | `http://auth:8000` | 없음 |
| `auth-me` | `/api/v1/auth/me` | `http://auth:8000` | **선택 인증** (places와 같음, 12일차 [user-onboarding](user-onboarding.md)). 더 긴 접두사라 `auth`보다 먼저 잡힌다. 다른 경로로 새도 `X-User-Id`는 지워지므로 auth가 401 |
| `places` | `/api/v1/places` | `http://place:8080` | **선택 인증** (아래) |
| `map` | `/map/`, `~/map$` | `http://web:80` | 없음. 지도 페이지 정적 파일 ([web-map-page](web-map-page.md), 8일차 추가). 접두사 `/map`만 쓰면 `/mapx`도 web으로 가서 정확히 `/map`과 `/map/` 아래만 받는다 |
| `catch-all` | `/` | 없음 (`request-termination`) | 없음. `404 GATEWAY_NOT_FOUND` 봉투 |

- `/internal/**`, `/health/**`, recommend는 라우트가 없어 `catch-all`의 404가 된다 (내부 API 비노출)
- `/api/v1/places`는 bbox 조회, 추천, 앞으로의 상세/리뷰를 모두 포함한다. 리뷰 등록처럼 인증 필수 경로는 생길 때 별도 라우트로 나눈다

### 인증 정책 (`places` 라우트)
`jwt` 플러그인: `key_claim_name: iss`, `claims_to_verify: [exp]`, `anonymous: <anonymous consumer>`, `uri_param_names: []`, `cookie_names: []`. 토큰은 `Authorization` 헤더로만 받는다 (2026-11-15 구현 중 추가: Kong 기본값 `?jwt=`는 잘못된 값이 401 없이 비로그인으로 강등되고, 유효 토큰이 쿼리스트링으로 upstream 로그에 남는다). consumer `tastile-auth`의 `jwt_secrets`에 `key: tastile-auth`, `algorithm: RS256`, `rsa_public_key: <PEM>`.

| 요청 | 결과 |
|---|---|
| `Authorization` 없음 | 비로그인으로 통과. `X-User-Id` 없이 place로 → 추천은 `200 popularity` (4일차 결정 유지) |
| 유효한 토큰 | `X-User-Id: <sub>`를 넣어 place로 |
| 서명 불일치, 형식 오류, 다른 `iss`, `alg` 불일치(HS256/none), 만료 | `401 GATEWAY_INVALID_TOKEN` (봉투). place로 보내지 않는다 |

- `anonymous`를 설정하면 Kong `jwt`는 **잘못된 토큰도 익명으로 통과**시킨다. 그래서 아래 `post-function`이 "`Authorization` 헤더가 있는데 익명 consumer"이면 401로 끊는다. 잘못된/만료된 토큰이 조용히 비로그인으로 바뀌지 않게 하기 위함 (클라이언트가 갱신하도록)
- 401 응답에는 `WWW-Authenticate: Bearer` 헤더를 싣는다

### `X-User-Id` 주입과 위조 방지 (전역 `post-function`, access 단계)
Kong OSS에는 클레임 → 헤더 기능이 없어 `post-function`(Lua)으로 처리한다. 모든 라우트에 전역으로 붙인다.
1. 클라이언트가 보낸 `X-User-Id`를 **항상 제거**한다 (`kong.service.request.clear_header`). 모든 라우트, 인증 여부와 무관
2. consumer가 `tastile-auth`(인증 성공)이면 `jwt` 플러그인이 남긴 토큰(`kong.ctx.shared.authenticated_jwt_token`)의 payload를 디코딩해 `sub`를 `X-User-Id`로 설정
3. consumer가 익명인데 `Authorization` 헤더가 있으면 `401 GATEWAY_INVALID_TOKEN`으로 종료
- 실행 순서: `jwt`(우선순위 1450) → `post-function`(-1000)이라 인증 결과를 본 뒤 실행된다
- Lua에서 base64url/JSON 디코딩을 쓰므로 `KONG_UNTRUSTED_LUA=on`으로 샌드박스를 끈다. 설정 파일은 저장소에서 리뷰되고 Admin API가 닫혀 있어 "신뢰할 수 없는 Lua"가 들어올 경로가 없다 (결정 사항)

### `X-Request-Id`
- 전역 `correlation-id` 플러그인: `header_name: X-Request-Id`, `generator: uuid`, `echo_downstream: true`. 클라이언트가 보낸 값은 그대로 쓰고, 없으면 생성해 upstream과 응답에 싣는다
- gateway가 만든 401/404 응답에도 같은 헤더가 실린다 (인수 조건으로 확인)

### 오류 응답
| 상태 | errorCode | 만드는 곳 |
|---|---|---|
| 401 | `GATEWAY_INVALID_TOKEN` | `post-function` (`kong.response.exit`, 봉투 JSON) |
| 404 | `GATEWAY_NOT_FOUND` | `catch-all` 라우트의 `request-termination` (`status_code: 404`, `content_type: application/json`, 봉투 본문) |
| 502/503/504 | (Kong 기본 `{"message": ...}`) | 업스트림 다운/타임아웃. 승인 질문 3번 |
- 업스트림(auth, place)이 만든 응답은 손대지 않고 그대로 전달한다

### 호출 제한, CORS
- 둘 다 이번 범위에서 넣지 않는다 (승인 질문 2번). 호출 제한은 7일차 부하 테스트가 gateway를 지날 때 결과를 왜곡하고, CORS는 지도 페이지(7일차)의 출처가 정해질 때 넣는다. → 8일차: 지도 페이지를 `/map` 라우트로 API와 같은 출처에 두어 CORS는 넣지 않는다

### compose 변경
| 대상 | 변경 |
|---|---|
| `gateway` (신규) | `image: kong:3.9.1`, `profiles: ["app"]`, 환경변수 `KONG_DATABASE=off`, `KONG_DECLARATIVE_CONFIG=/tmp/kong.yml`, `KONG_ADMIN_LISTEN=off`, `KONG_STATUS_LISTEN=0.0.0.0:8100`, `KONG_UNTRUSTED_LUA=on`, `KONG_PROXY_ACCESS_LOG=/dev/stdout`, `KONG_PROXY_ERROR_LOG=/dev/stderr`. 위 두 마운트, `entrypoint: ["/gateway/render.sh"]`(렌더 후 원래 엔트리포인트로 `kong docker-start` exec). 포트 `9000:8000`. healthcheck `kong health`. `depends_on: auth(service_healthy), place(service_started)` |
| `auth`, `place`, `recommend` | 호스트 포트를 **`127.0.0.1`에만 바인딩** (`127.0.0.1:8000:8000` 등). 개발 중 직접 호출(Bruno 직접 요청, 4일차 실행 순서)은 유지하되 외부 네트워크에서 `X-User-Id`를 위조해 우회하는 경로를 닫는다 |
- gateway 호스트 포트 9000: 8000(auth)·8001(recommend)·8080(place)과 겹치지 않게. 운영(k8s)에서는 gateway만 노출된다
- place에 healthcheck가 없어 gateway는 place `service_started`만 기다린다 (place `/health/*`는 별도 과제로 남아 있음)

### 개발용 토큰 발급 스크립트 (auth, 승인 질문 1번)
- `seoul_restaurant_recsys_auth/scripts/issue_dev_token.py --sub 1000000 [--expired] [--wrong-key]`
  - 기본: `.keys/private.pem`으로 auth와 같은 클레임(`sub`, `iat`, `exp`=+15분, `iss=tastile-auth`)의 토큰 출력
  - `--expired`: `exp`를 과거로 (만료 확인용)
  - `--wrong-key`: 즉석에서 만든 다른 RSA 키로 서명 (서명 불일치 확인용)
- 토큰 생성은 기존 `JwtTokenIssuer`를 재사용한다 (클레임 정의가 둘로 갈리지 않게). 개발 도구라 서비스 코드에는 포함되지 않고 이미지에도 들어가지 않는다 (`.dockerignore`의 `scripts`)
- auth 서비스 동작·API는 바뀌지 않는다

### Bruno
- `environments/local.bru`에 `gatewayUrl: http://localhost:9000` 추가
- 새 폴더 `bruno/gateway/`: ① 가입 ② 로그인(토큰 저장) ③ 토큰으로 추천 → `popularity`(신규 유저) ④ 개발 토큰(`devToken` 변수에 스크립트 출력 붙여넣기)으로 추천 → `als` ⑤ 토큰 없이 추천 → `popularity` ⑥ 잘못된 토큰 → 401 ⑦ `X-User-Id` 위조 + 토큰 없음 → `popularity` ⑧ `/internal/v1/rank` → 404. 각 요청에 `tests` 블록
- 기존 직접 호출 폴더(`auth/`, `place/`, `recommend/`, `health/`)는 그대로 둔다 (서비스 단독 디버깅용)

### 실행 순서 (README에 추가할 부분)
```bash
(cd seoul_restaurant_recsys_auth && uv run python -m scripts.generate_dev_keys)   # 이미 있으면 생략
docker compose --env-file .env.dev --profile app up -d --build --wait
# (4일차 실행 순서의 데이터 적재·학습)
TOKEN=$(curl -s localhost:9000/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"me@example.com","password":"pass1234word"}' | jq -r .result.accessToken)  # 가입 후
curl -s "localhost:9000/api/v1/places/recommend?bbox=$BBOX&limit=10" -H "Authorization: Bearer $TOKEN"   # popularity (이력 없는 신규 유저)
DEV=$(cd seoul_restaurant_recsys_auth && uv run python -m scripts.issue_dev_token --sub 1000000)
curl -s "localhost:9000/api/v1/places/recommend?bbox=$BBOX&limit=10" -H "Authorization: Bearer $DEV"     # als
```

## 인수 조건
### 단위 (auth, DB 불필요)
- [ ] Given `--sub 1000000` When 개발 토큰을 만들면 Then 공개키로 RS256 검증되고 `sub="1000000"`, `iss="tastile-auth"`, `exp - iat = 900`이다
- [ ] Given `--expired` Then `exp`가 현재보다 과거다
- [ ] Given `--wrong-key` Then `.keys/public.pem`으로는 서명 검증이 실패한다
- [ ] Given `--sub 0`, `--sub abc` Then 종료 코드 2

### 렌더 (셸, Docker 불필요)
- [ ] Given 템플릿과 `public.pem` When `render.sh`를 실행하면 Then 결과 YAML이 파싱되고 `rsa_public_key` 값이 PEM 원문과 바이트 단위로 같다 (줄바꿈 보존)
- [ ] Given `public.pem` 없음 Then 0이 아닌 종료 코드와 안내 메시지

### gateway 종단 (compose, 자동: `gateway/smoke.sh` 또는 `bru run bruno/gateway --env local`)
전제: `--profile app up --wait`, 학습 완료, 가입한 유저 1명, 개발 토큰.
- [ ] Given 로그인 토큰 When `GET :9000/api/v1/places/recommend` Then `200`, `strategy=popularity`
- [ ] Given 학습된 합성 유저의 개발 토큰 Then `200`, `strategy=als`
- [ ] Given 토큰 없음 Then `200`, `strategy=popularity`
- [ ] Given 토큰 없음 + `X-User-Id: 1000000` Then `strategy=popularity` (클라이언트 헤더가 제거됨)
- [ ] Given 로그인 토큰 + `X-User-Id: 1000000` Then 토큰의 유저로 처리된다 (`strategy=popularity`, 합성 유저의 `als`가 아님)
- [ ] Given `--wrong-key` 토큰, `--expired` 토큰, `Bearer abc`, HS256으로 서명한 토큰(공개키 PEM을 HMAC 비밀로 쓴 알고리즘 혼동 포함), `iss`가 다른 토큰 각각 Then `401`, `{"code":401,"result":{"errorCode":"GATEWAY_INVALID_TOKEN",...}}`, `WWW-Authenticate: Bearer`
- [ ] Given 토큰 없음 When `GET :9000/api/v1/places?bbox=...` Then `200` (bbox 조회는 비로그인 허용)
- [ ] Given `Authorization` 없이 `?jwt=<유효한 개발 토큰>` When 추천 Then `strategy=popularity` (쿼리 토큰은 무시된다)
- [ ] Given `POST :9000/api/v1/auth/signup` → `login` → `refresh` Then auth 직접 호출과 같은 상태/본문이다
- [ ] Given `POST :9000/internal/v1/rank`, `GET :9000/health/ready`, `GET :9000/nope` Then `404 GATEWAY_NOT_FOUND` 봉투
- [ ] Given `X-Request-Id: gw-1` Then 응답 헤더 `X-Request-Id: gw-1`이고 place 로그에 `gw-1`이 남는다. 헤더 없이 요청하면 응답에 UUID가 있다. 401/404 응답에도 헤더가 있다
- [ ] Given place 오류(예: `bbox=abc`) Then gateway가 place의 `400 PLACE_INVALID_BBOX` 봉투를 그대로 전달한다

### 구성 확인 (수동)
- [ ] Given `docker compose ps` Then gateway가 healthy이고, auth/place/recommend의 호스트 포트가 `127.0.0.1`에만 바인딩돼 있다
- [ ] Given 호스트에서 `curl localhost:9001/` 등 Admin API 포트 Then 연결되지 않는다 (Admin API 꺼짐)
- [ ] Given `.keys/public.pem` 삭제 후 gateway 재기동 Then gateway가 기동하지 않고(compose 또는 render 오류) 호스트에 `public.pem` 디렉터리가 생기지 않는다
- [ ] Given profile 없이 `up -d` Then postgres/redis만 뜬다 (기존 동작)

## 구현 범위
| 위치 | 파일 |
|---|---|
| `gateway/` | `kong.yml.tmpl`(서비스·라우트·consumer·플러그인), `render.sh`, `smoke.sh`(종단 인수 조건을 curl로 검사, 실패 시 종료 코드 1), `README.md`(한 문단: 구조와 실행) |
| auth | `scripts/issue_dev_token.py` + 단위 테스트 (서비스 코드 변경 없음) |
| compose | `gateway` 서비스, 앱 포트 `127.0.0.1` 바인딩 |
| Bruno | `environments/local.bru`, `bruno/gateway/*.bru` |
| README | 실행 순서에 gateway 경유 호출 추가 |

## 비범위
- 호출 제한(rate-limiting), CORS (승인 질문 2번)
- JWKS 엔드포인트, `kid`/다중 키 공존 회전, 토큰 폐기(블랙리스트)
- 인증 필수 라우트 (리뷰 등록 등은 해당 기능 스펙에서)
- Kong 기본 오류(502/503/504)를 봉투로 바꾸기 (승인 질문 3번)
- Admin API, Kong DB 모드, decK, 커스텀 Kong 플러그인, Konnect
- place `/health/*`, 운영(k8s Ingress) 구성, TLS

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| DB-less 선언형 | 설정이 파일 하나로 저장소에 남고 Kong용 DB가 필요 없다. 라우트가 3개뿐 | DB 모드 + Admin API(상태가 DB에 숨고 Postgres 의존 추가), decK 동기화 |
| 이미지 `kong:3.9.1` 고정 | 재현 가능한 빌드 (4일차 uv 이미지 고정과 같은 이유) | `kong:latest` |
| 공개키는 템플릿 + 기동 시 렌더 | 키가 개발자마다 달라 커밋할 수 없고, 수동 생성 단계를 없앤다. 생성물이 저장소에 남지 않는다 | `kong.yml`에 PEM 커밋(로컬 키와 불일치), 수동 `render` 후 gitignore 파일(단계 하나 늘고 잊기 쉬움), env vault 참조 `{vault://env/...}`(`jwt_secrets.rsa_public_key`가 참조 가능한 필드인지 불확실), auth JWKS(OSS `jwt`가 못 읽음) |
| `jwt` 플러그인 + `post-function` | OSS 기본 플러그인만으로 검증·헤더 주입·위조 제거를 한다 | 커스텀 Lua 플러그인(패키징·테스트 비용), `openid-connect`(Enterprise), 각 서비스가 JWT 검증(기획서 원칙 위반) |
| `post-function`이 `X-User-Id`를 항상 지우고 다시 설정 | 위조 방지를 한 곳에서, 모든 라우트에 적용 | `request-transformer`로 제거 + 별도 주입(두 군데로 나뉨) |
| `KONG_UNTRUSTED_LUA=on` | 디코딩에 `cjson`과 base64가 필요하다. 설정은 리뷰되는 파일뿐이고 Admin API가 꺼져 있다 | 샌드박스 유지 + `untrusted_lua_sandbox_requires` 허용 목록(샌드박스 안에서 `ngx.decode_base64` 사용 가능 여부가 불확실) |
| `/api/v1/places` 선택 인증, 토큰 없는 추천은 `200 popularity` | 4일차 결정 유지. 지도는 비로그인도 보고, "신규 유저는 인기순"과 같은 경험 | 추천 경로만 인증 필수 401(라우트 분리 필요, 비로그인 지도 경험 저하) |
| 잘못된/만료 토큰은 401 | 토큰을 보냈다는 것은 로그인 의도다. 조용히 비로그인으로 바꾸면 클라이언트가 갱신할 기회를 놓치고 결과가 이유 없이 바뀐다 | 익명으로 강등(Kong `anonymous` 기본 동작) |
| 401 사유를 하나의 코드로 | 클라이언트의 대응(갱신 → 재로그인)이 같다. 만료 판정을 따로 하려면 Lua가 늘어난다 | `GATEWAY_TOKEN_EXPIRED` 분리 |
| `catch-all` + `request-termination`으로 404 봉투 | 설정만으로 봉투를 맞추고 내부 경로 차단을 명시한다 | Kong 기본 404 `{"message":"no Route matched..."}` |
| 호출 제한·CORS 제외 | 7일차 부하 수치 왜곡 방지, 프론트 출처 미정 | 지금 `rate-limiting`(local) 추가 |
| 앱 포트는 `127.0.0.1` 바인딩으로 유지 | 직접 디버깅과 4일차 실행 순서를 깨지 않으면서 외부에서의 헤더 위조 우회를 막는다 | 앱 포트 제거(디버깅·Bruno 직접 호출 불가), 그대로 `0.0.0.0`(같은 네트워크에서 `X-User-Id` 위조 가능) |
| gateway 호스트 포트 9000 | 기존 포트와 충돌 없음, 기존 문서·Bruno 수정 최소 | 8000(auth 포트 이동 필요) |
| 개발용 토큰 스크립트 | 합성 유저 로그인 금지를 유지하면서 gateway 경유 `als`와 만료/위조 토큰을 재현할 수 있다 | 합성 유저에 비밀번호 부여(auth 규칙 위반), 가입 유저에 이벤트 적재(6일차 이벤트 경로 이전이라 수작업 SQL 필요) |

## 승인 질문
> 2026-11-15 사용자 승인: 1 추가, 2 제외, 3 `api.md`에 예외 한 줄 추가(팀장이 구현 PR에서), 4 유지. 모두 아래 추천안대로.

1. **개발용 토큰 발급 스크립트**(`auth/scripts/issue_dev_token.py`): 합성 유저는 로그인할 수 없어, 없으면 gateway 경유 `als`와 만료/위조 토큰 확인이 불가능하다. 추천: 추가한다
2. **호출 제한·CORS**: 기획서 3절은 gateway 역할에 "호출 제한"을 적는다. 추천: 5일차에는 넣지 않고, CORS는 7일차 지도 페이지와, 호출 제한은 7일차 부하 테스트 뒤에 판단
3. **Kong 기본 오류 형식**: gateway가 만드는 401/404만 봉투로 맞추고 502/503/504는 Kong 기본 `{"message"}`로 둔다 (`api.md` 예외). 추천: 이대로 두고 `api.md`에 "gateway 자체 오류 중 업스트림 장애는 예외" 한 줄 추가
4. **토큰 없는 추천 = 200 인기순** 유지 (4일차 "5일차에 다시 정한다" 항목). 추천: 유지

## 이후 변경 (7일차, 2026-11-28 승인)
- 접근 로그: `KONG_PROXY_ACCESS_LOG` 텍스트 대신 `file-log` 플러그인으로 JSON을 stdout에 ([infra-json-logging](infra-json-logging.md))
- 워커 2개(`KONG_NGINX_WORKER_PROCESSES=2`): 6일차 측정 1.03GiB 메모리 절감 ([infra-observability](infra-observability.md))
- 요청 로그의 `userId`는 post-function이 주입한 값만 쓴다(`kong.ctx.shared`). 조기 종료 라우트(catch-all 404 등)에서 클라이언트가 보낸 `X-User-Id`가 기록되지 않게 한다 (D7-T1 테스터 Minor)
- 업스트림 DNS 캐시 짧게(`KONG_DNS_VALID_TTL` 등): 앱 컨테이너만 재생성하면 Kong이 옛 IP로 보내 다른 서비스로 라우팅되는 문제가 D7-T1에서 관찰됨
- 라우트 `/map` → `web` 추가. 지도 페이지가 API와 같은 출처라 CORS는 넣지 않는다 (승인 질문 2번의 "CORS는 7일차" 결정) ([web-map-page](web-map-page.md))

## 확신이 약한 부분
- `kong:3.9.1` 태그 존재와 OSS 여부: Kong이 3.9 이후 OSS 이미지 배포를 줄였다고 알고 있어 3.9.x를 골랐다. 구현 첫 단계에서 확인
- Kong `jwt`가 `anonymous` 설정 시 **잘못된 토큰도** 익명으로 통과시키는지, 인증 후 토큰을 `kong.ctx.shared.authenticated_jwt_token`에 남기는지: 3.x 소스 기준 기억이다. 종단 인수 조건(잘못된 토큰 → 401, 유효 토큰 → `X-User-Id`)이 이를 검증한다. 다르면 `post-function`의 판정 방식만 바뀐다
- `correlation-id`가 `request-termination`/`post-function`의 조기 종료 응답에도 `X-Request-Id`를 싣는지 확실하지 않다. 안 실리면 `post-function`에서 직접 헤더를 붙인다
- Kong 공식 이미지의 원래 엔트리포인트 경로(`/docker-entrypoint.sh`)와 `sh`/`awk` 존재 여부: 렌더 스크립트가 여기에 기댄다
- HS256 토큰 거부: consumer의 `algorithm: RS256`과 토큰 헤더 `alg`가 다르면 Kong이 거부한다고 알고 있다 (알고리즘 혼동 공격 방지). 인수 조건으로 확인
