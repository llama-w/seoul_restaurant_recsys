#!/bin/sh
# gateway 종단 확인 (spec/features/gateway-kong.md "gateway 종단"). 실패가 하나라도 있으면 종료 코드 1.
# 전제: docker compose --env-file .env.dev --profile app up -d --build --wait (추천은 기본 engine=taste)
# 필요: curl, jq, uv, docker. 실행: sh gateway/smoke.sh
# 주의: engine=taste 는 recommend 를 부르지 않는다. 마지막 검사에서 recommend 를 잠깐 pause 해도 추천이
#       그대로인지 본다 (중단돼도 trap이 unpause).
#       끝나면(중단돼도) 이 실행이 가입시킨 계정 2개와 그 취향·즐겨찾기를 지운다 (id 와 이메일이 모두 맞을 때만).
#       지도 페이지 검사는 web 컨테이너를 시험 키로 두 번 다시 만들고, 끝나면 .env.dev 값으로 되돌린다 (trap 포함).
set -u

GW=${GATEWAY_URL:-http://localhost:9000}
AUTH=${AUTH_URL:-http://localhost:8000}
PLACE=${PLACE_URL:-http://localhost:8080}
ALS_USER=${ALS_USER:-1000000}
BBOX=${BBOX:-126.97,37.55,127.00,37.58}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
AUTH_DIR="$ROOT/seoul_restaurant_recsys_auth"
WORK=$(mktemp -d)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
# web 을 .env.dev 값으로 다시 만든다 (시험 키 환경변수를 지우고)
restore_web() { env -u NAVER_MAP_CLIENT_ID -u NAVER_MAP_CLIENT_SECRET docker compose --project-directory "$ROOT" \
  --env-file "$ROOT/.env.dev" --profile app up -d --force-recreate --wait web >/dev/null 2>&1; }
db_sql() { compose exec -T postgres psql -U postgres -d "$1" -v ON_ERROR_STOP=1 -Atc "$2"; }
CREATED=
# 이 실행이 가입시킨 계정만: "<id>:<email>" 목록
cleanup_accounts() {
  for pair in $CREATED; do
    id=${pair%%:*}
    email=${pair#*:}
    case "$id" in '' | *[!0-9]*) continue ;; esac
    db_sql place "DELETE FROM user_food_preference WHERE user_id = $id" >/dev/null
    db_sql place "DELETE FROM bookmark WHERE user_id = $id" >/dev/null
    db_sql auth "DELETE FROM users WHERE id = $id AND email = '$email'" >/dev/null
  done
}
trap 'cleanup_accounts; rm -rf "$WORK"; [ -f "$WORK.paused" ] && compose unpause recommend >/dev/null 2>&1; rm -f "$WORK.paused";
  [ -f "$WORK.web" ] && restore_web; rm -f "$WORK.web"' EXIT

pass=0
fail=0
check() { # check <이름> <명령...>
  name=$1
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   - $name"
  else
    fail=$((fail + 1))
    echo "FAIL - $name"
  fi
}

# req <이름> <curl 인자...>: 상태는 $WORK/<이름>.status, 헤더 .headers, 본문 .body
req() {
  n=$1
  shift
  curl -s -o "$WORK/$n.body" -D "$WORK/$n.headers" -w '%{http_code}' "$@" > "$WORK/$n.status"
}
status_is() { [ "$(cat "$WORK/$1.status")" = "$2" ]; }
jq_is() { [ "$(jq -r "$2" "$WORK/$1.body" 2>/dev/null)" = "$3" ]; }
header_is() { tr -d '\r' < "$WORK/$1.headers" | grep -qi "^$2: $3\$"; }
header_matches() { tr -d '\r' < "$WORK/$1.headers" | grep -qiE "^$2: $3\$"; }

dev_token() { (cd "$AUTH_DIR" && uv run --quiet python -m scripts.issue_dev_token "$@"); }
# 위조 토큰 (클레임은 유효):
#   hs256          임의 비밀로 서명한 HS256
#   hs256-pubkey   공개키 PEM을 HMAC 비밀로 쓴 HS256 (알고리즘 혼동 공격). PyJWT는 이 서명을 거부하므로 직접 만든다
#   other-iss      개발 개인키로 서명했지만 iss가 다르다
forged_token() {
  (cd "$AUTH_DIR" && uv run --quiet python - "$@" <<'EOF'
import base64
import hashlib
import hmac
import json
import sys
import time
from pathlib import Path

import jwt

def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()

kind = sys.argv[1]
now = int(time.time())
claims = {"sub": "1000000", "iat": now, "exp": now + 900, "iss": "tastile-auth"}
if kind == "hs256":
    print(jwt.encode(claims, "hs256-secret-that-kong-does-not-know", algorithm="HS256"))
elif kind == "hs256-pubkey":
    header = b64url(json.dumps({"alg": "HS256", "typ": "JWT"}).encode())
    payload = b64url(json.dumps(claims).encode())
    signing_input = f"{header}.{payload}".encode()
    secret = Path(".keys/public.pem").read_bytes()
    signature = b64url(hmac.new(secret, signing_input, hashlib.sha256).digest())
    print(f"{header}.{payload}.{signature}")
elif kind == "other-iss":
    claims["iss"] = "someone-else"
    print(jwt.encode(claims, Path(".keys/private.pem").read_text(), algorithm="RS256"))
EOF
  )
}

RECOMMEND="$GW/api/v1/places/recommend?bbox=$BBOX&limit=10"

# --- 가입/로그인/갱신: gateway 경유와 auth 직접이 같은 상태/본문 구조 ---
EMAIL="smoke-$(date +%s)-$$@example.com"
PASSWORD=pass1234word
body() { printf '{"email":"%s","password":"%s"}' "$1" "$PASSWORD"; }
req gw_signup -X POST "$GW/api/v1/auth/signup" -H 'Content-Type: application/json' -d "$(body "$EMAIL")"
req direct_signup -X POST "$AUTH/api/v1/auth/signup" -H 'Content-Type: application/json' -d "$(body "direct-$EMAIL")"
same_shape() { [ "$(cat "$WORK/$1.status")" = "$(cat "$WORK/$2.status")" ] \
  && [ "$(jq -c '[paths]' "$WORK/$1.body")" = "$(jq -c '[paths]' "$WORK/$2.body")" ]; }
same_body() { [ "$(cat "$WORK/$1.status")" = "$(cat "$WORK/$2.status")" ] \
  && [ "$(jq -cS . "$WORK/$1.body")" = "$(jq -cS . "$WORK/$2.body")" ]; }
check "signup via gateway: 201" status_is gw_signup 201
CREATED="$(jq -r '.result.id // empty' "$WORK/gw_signup.body"):$EMAIL $(jq -r '.result.id // empty' "$WORK/direct_signup.body"):direct-$EMAIL"
check "signup via gateway: same body shape as direct" same_shape gw_signup direct_signup
req gw_dup -X POST "$GW/api/v1/auth/signup" -H 'Content-Type: application/json' -d "$(body "$EMAIL")"
req direct_dup -X POST "$AUTH/api/v1/auth/signup" -H 'Content-Type: application/json' -d "$(body "$EMAIL")"
check "duplicate signup: identical status/body via gateway and direct" same_body gw_dup direct_dup

req gw_login -X POST "$GW/api/v1/auth/login" -H 'Content-Type: application/json' -d "$(body "$EMAIL")"
req direct_login -X POST "$AUTH/api/v1/auth/login" -H 'Content-Type: application/json' -d "$(body "direct-$EMAIL")"
check "login via gateway: 200" status_is gw_login 200
check "login via gateway: same body shape as direct" same_shape gw_login direct_login
TOKEN=$(jq -r .result.accessToken "$WORK/gw_login.body")
REFRESH=$(jq -r .result.refreshToken "$WORK/gw_login.body")
DIRECT_REFRESH=$(jq -r .result.refreshToken "$WORK/direct_login.body")

req gw_refresh -X POST "$GW/api/v1/auth/refresh" -H 'Content-Type: application/json' -d "{\"refreshToken\":\"$REFRESH\"}"
req direct_refresh -X POST "$AUTH/api/v1/auth/refresh" -H 'Content-Type: application/json' -d "{\"refreshToken\":\"$DIRECT_REFRESH\"}"
check "refresh via gateway: 200" status_is gw_refresh 200
check "refresh via gateway: same body shape as direct" same_shape gw_refresh direct_refresh
req gw_bad_login -X POST "$GW/api/v1/auth/login" -H 'Content-Type: application/json' -d "$(body "nobody-$EMAIL")"
req direct_bad_login -X POST "$AUTH/api/v1/auth/login" -H 'Content-Type: application/json' -d "$(body "nobody-$EMAIL")"
check "failed login: identical status/body via gateway and direct" same_body gw_bad_login direct_bad_login

# --- 추천: 인증 정책 ---
req login_rec "$RECOMMEND" -H "Authorization: Bearer $TOKEN"
check "login token -> 200 popularity" sh -c "[ \"\$(cat '$WORK/login_rec.status')\" = 200 ] && [ \"\$(jq -r .result.strategy '$WORK/login_rec.body')\" = popularity ]"

DEV=$(dev_token --sub "$ALS_USER")
req dev_rec "$RECOMMEND" -H "Authorization: Bearer $DEV"
check "dev token (user $ALS_USER, no taste) -> 200 popularity" sh -c "[ \"\$(cat '$WORK/dev_rec.status')\" = 200 ] && [ \"\$(jq -r .result.strategy '$WORK/dev_rec.body')\" = popularity ]"

req anon_rec "$RECOMMEND"
check "no token -> 200 popularity" sh -c "[ \"\$(cat '$WORK/anon_rec.status')\" = 200 ] && [ \"\$(jq -r .result.strategy '$WORK/anon_rec.body')\" = popularity ]"

req spoof_rec "$RECOMMEND" -H "X-User-Id: $ALS_USER"
check "no token + spoofed X-User-Id -> popularity" jq_is spoof_rec .result.strategy popularity

req spoof_login_rec "$RECOMMEND" -H "Authorization: Bearer $TOKEN" -H "X-User-Id: $ALS_USER"
check "login token + spoofed X-User-Id -> token user (popularity)" jq_is spoof_login_rec .result.strategy popularity

# --- 로그아웃 (spec/features/auth-logout-session.md): 액세스 토큰 없이 된다 ---
req logout -X POST "$GW/api/v1/auth/logout" -H 'Content-Type: application/json' -d '{"refreshToken":"unknown"}'
check "logout without access token -> 200" jq_is logout .result.loggedOut true

# --- 내 정보 /api/v1/auth/me (spec/features/user-onboarding.md): 선택 JWT 검증, X-User-Id 위조 불가 ---
MY_ID=$(jq -r .result.id "$WORK/gw_signup.body")
ME="$GW/api/v1/auth/me"
status_code_is() { [ "$(cat "$WORK/$1.status")" = "$2" ] && [ "$(jq -r .result.errorCode "$WORK/$1.body" 2>/dev/null)" = "$3" ]; }
req me_token "$ME" -H "Authorization: Bearer $TOKEN" -H "X-User-Id: $ALS_USER"
check "me: login token + spoofed X-User-Id -> 200 own id" sh -c "[ \"\$(cat '$WORK/me_token.status')\" = 200 ] && [ \"\$(jq -r .result.id '$WORK/me_token.body')\" = '$MY_ID' ]"
check "me: response has a nickname" sh -c "jq -e '.result.nickname | type == \"string\" and length >= 2' '$WORK/me_token.body' >/dev/null"
req me_anon "$ME"
check "me: no token -> 401 AUTH_AUTH_REQUIRED" status_code_is me_anon 401 AUTH_AUTH_REQUIRED
req me_spoof "$ME" -H "X-User-Id: $MY_ID"
check "me: no token + spoofed X-User-Id -> 401 AUTH_AUTH_REQUIRED" status_code_is me_spoof 401 AUTH_AUTH_REQUIRED
req me_patch_spoof -X PATCH "$ME" -H "X-User-Id: $MY_ID" -H 'Content-Type: application/json' -d '{"nickname":"위조 닉네임"}'
check "me: PATCH with spoofed X-User-Id only -> 401 AUTH_AUTH_REQUIRED" status_code_is me_patch_spoof 401 AUTH_AUTH_REQUIRED
req me_bad "$ME" -H "Authorization: Bearer abc" -H "X-User-Id: $MY_ID"
check "me: invalid token -> 401 GATEWAY_INVALID_TOKEN" status_code_is me_bad 401 GATEWAY_INVALID_TOKEN
req me_expired "$ME" -H "Authorization: Bearer $(dev_token --sub "$MY_ID" --expired)"
check "me: expired token -> 401 GATEWAY_INVALID_TOKEN" status_code_is me_expired 401 GATEWAY_INVALID_TOKEN
SMOKE_NICK="smoke $(($$ % 100000))"
req me_patch -X PATCH "$ME" -H "Authorization: Bearer $TOKEN" -H "X-User-Id: $ALS_USER" -H 'Content-Type: application/json' -d "{\"nickname\":\"$SMOKE_NICK\"}"
check "me: PATCH with login token changes own nickname" sh -c "[ \"\$(cat '$WORK/me_patch.status')\" = 200 ] && [ \"\$(jq -r .result.id '$WORK/me_patch.body')\" = '$MY_ID' ]"
# auth-me 라우트를 비껴가는 경로 변형도 위조한 X-User-Id 로는 남의 정보가 나오지 않는다 (기존 auth 라우트로 가도 헤더가 지워진다)
me_variants_never_trust_header() {
  for p in "/api/v1/auth/me/" "/api/v1/auth//me" "/api/v1/auth/./me" "/api/v1/auth/x/../me" \
    "/api/v1/auth/%6De" "/api/v1/auth/me%2F" "/api/v1/auth/me?x=1" "/API/v1/auth/me" "/api/v1/auth/ME"; do
    code=$(curl -s --path-as-is -o "$WORK/me_variant.body" -w '%{http_code}' "$GW$p" -H "X-User-Id: $MY_ID")
    if [ "$code" = 200 ] || grep -q '"nickname"' "$WORK/me_variant.body"; then
      echo "  leaked via $p ($code)"
      return 1
    fi
  done
}
check "me: path variants + spoofed X-User-Id never reach a trusted /me" me_variants_never_trust_header

# --- 음식 목록·취향 (spec/features/user-onboarding.md): 위조 X-User-Id 로 남의 취향을 보거나 바꿀 수 없다 ---
PREFS="$GW/api/v1/places/preferences"
req food_types "$GW/api/v1/places/food-types"
check "food-types without token -> 200 with 12 featured" sh -c "[ \"\$(cat '$WORK/food_types.status')\" = 200 ] && [ \"\$(jq '.result.featured | length' '$WORK/food_types.body')\" = 12 ]"
req pref_spoof "$PREFS" -H "X-User-Id: $ALS_USER"
check "preferences: no token + spoofed X-User-Id -> 401 PLACE_AUTH_REQUIRED" status_code_is pref_spoof 401 PLACE_AUTH_REQUIRED
req pref_put_spoof -X PUT "$PREFS" -H "X-User-Id: $ALS_USER" -H 'Content-Type: application/json' -d '{"likes":["SUSHI"],"dislikes":[]}'
check "preferences: PUT with spoofed X-User-Id only -> 401 PLACE_AUTH_REQUIRED" status_code_is pref_put_spoof 401 PLACE_AUTH_REQUIRED
req pref_put -X PUT "$PREFS" -H "Authorization: Bearer $TOKEN" -H "X-User-Id: $ALS_USER" -H 'Content-Type: application/json' -d '{"likes":["PORK"],"dislikes":["CAFE"]}'
check "preferences: PUT with login token -> 200 onboarded" jq_is pref_put .result.onboarded true
req pref_get "$PREFS" -H "Authorization: Bearer $TOKEN"
check "preferences: GET with login token -> own saved likes" jq_is pref_get '.result.likes | join(",")' PORK
req pref_victim "$PLACE/api/v1/places/preferences" -H "X-User-Id: $ALS_USER"
check "preferences: spoofed user ($ALS_USER) was not changed" jq_is pref_victim '.result.likes | index("PORK") == null' true
req pref_bad -X PUT "$PREFS" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d '{"likes":["SUSHI","PIZZA","BURGER","PORK"],"dislikes":[]}'
check "preferences: 4 likes -> 400 PLACE_INVALID_PREFERENCE" status_code_is pref_bad 400 PLACE_INVALID_PREFERENCE
req pref_rec "$RECOMMEND" -H "Authorization: Bearer $TOKEN"
check "recommend for a new user who likes PORK -> strategy preference" jq_is pref_rec .result.strategy preference
# 취향이 있는 유저(PORK)를 위조해도 그 유저의 추천이 나오지 않는다
req pref_dev_rec "$RECOMMEND" -H "Authorization: Bearer $(dev_token --sub "$MY_ID")"
check "dev token for the PORK user -> preference" jq_is pref_dev_rec .result.strategy preference
req pref_spoof_rec "$RECOMMEND" -H "X-User-Id: $MY_ID"
check "no token + spoofed X-User-Id (PORK user) -> popularity" jq_is pref_spoof_rec .result.strategy popularity
DIRECT_TOKEN=$(jq -r .result.accessToken "$WORK/direct_login.body")
req pref_other_rec "$RECOMMEND" -H "Authorization: Bearer $DIRECT_TOKEN" -H "X-User-Id: $MY_ID"
check "other login token + spoofed X-User-Id (PORK user) -> token user (popularity)" jq_is pref_other_rec .result.strategy popularity

# --- 즐겨찾기 (spec/features/place-bookmarks.md): 위조 X-User-Id 로 남의 즐겨찾기를 보거나 바꿀 수 없다 ---
# 피해자 = 이 실행이 가입시킨 두 번째 계정(direct). 그 계정에 하나 저장해 두고 위조로 보기·바꾸기를 시도한다
VICTIM_ID=$(jq -r .result.id "$WORK/direct_signup.body")
req bm_places "$GW/api/v1/places?bbox=$BBOX&limit=2"
BM_ID=$(jq -r '.result.items[0].id // empty' "$WORK/bm_places.body")
BM_OTHER=$(jq -r '.result.items[1].id // empty' "$WORK/bm_places.body")
bookmarks_of() { db_sql place "SELECT coalesce(string_agg(restaurant_id::text, ',' ORDER BY restaurant_id), '-') FROM bookmark WHERE user_id = $1"; }
req bm_victim_put -X PUT "$GW/api/v1/places/$BM_ID/bookmark" -H "Authorization: Bearer $DIRECT_TOKEN"
check "bookmark: PUT with login token -> 200" status_is bm_victim_put 200
VICTIM_BEFORE=$(bookmarks_of "$VICTIM_ID")
check "bookmark: saved for the token user" [ "$VICTIM_BEFORE" = "$BM_ID" ]
req bm_spoof_list "$GW/api/v1/places/bookmarks" -H "X-User-Id: $VICTIM_ID"
check "bookmarks: GET with spoofed X-User-Id only -> 401 PLACE_AUTH_REQUIRED" status_code_is bm_spoof_list 401 PLACE_AUTH_REQUIRED
req bm_spoof_put -X PUT "$GW/api/v1/places/$BM_OTHER/bookmark" -H "X-User-Id: $VICTIM_ID"
check "bookmark: PUT with spoofed X-User-Id only -> 401 PLACE_AUTH_REQUIRED" status_code_is bm_spoof_put 401 PLACE_AUTH_REQUIRED
req bm_spoof_del -X DELETE "$GW/api/v1/places/$BM_ID/bookmark" -H "X-User-Id: $VICTIM_ID"
check "bookmark: DELETE with spoofed X-User-Id only -> 401 PLACE_AUTH_REQUIRED" status_code_is bm_spoof_del 401 PLACE_AUTH_REQUIRED
req bm_other_list "$GW/api/v1/places/bookmarks" -H "Authorization: Bearer $TOKEN" -H "X-User-Id: $VICTIM_ID"
check "bookmarks: other login token + spoofed X-User-Id -> own empty list" sh -c "[ \"\$(cat '$WORK/bm_other_list.status')\" = 200 ] && [ \"\$(jq '.result.items | length' '$WORK/bm_other_list.body')\" = 0 ]"
req bm_other_del -X DELETE "$GW/api/v1/places/$BM_ID/bookmark" -H "Authorization: Bearer $TOKEN" -H "X-User-Id: $VICTIM_ID"
req bm_other_put -X PUT "$GW/api/v1/places/$BM_OTHER/bookmark" -H "Authorization: Bearer $TOKEN" -H "X-User-Id: $VICTIM_ID"
check "bookmark: other login token + spoofed X-User-Id PUT/DELETE -> 200 on own bookmarks" sh -c \
  "[ \"\$(cat '$WORK/bm_other_del.status')\" = 200 ] && [ \"\$(cat '$WORK/bm_other_put.status')\" = 200 ]"
check "bookmark: spoofed victim's bookmarks unchanged" [ "$(bookmarks_of "$VICTIM_ID")" = "$VICTIM_BEFORE" ]
check "bookmark: the PUT went to the token user" [ "$(bookmarks_of "$MY_ID")" = "$BM_OTHER" ]
req bm_victim_list "$GW/api/v1/places/bookmarks" -H "Authorization: Bearer $DIRECT_TOKEN"
check "bookmarks: GET with login token -> own list" jq_is bm_victim_list '[.result.items[].id] | map(tostring) | join(",")' "$BM_ID"

# 토큰은 Authorization 헤더로만 받는다 (Kong 기본값 ?jwt= 비활성)
req query_token_rec "$RECOMMEND&jwt=$DEV"
check "valid dev token in ?jwt= without Authorization -> popularity (ignored)" jq_is query_token_rec .result.strategy popularity

i=0
for t in "$(dev_token --sub "$ALS_USER" --wrong-key)" "$(dev_token --sub "$ALS_USER" --expired)" "abc" \
  "$(forged_token hs256)" "$(forged_token hs256-pubkey)" "$(forged_token other-iss)"; do
  i=$((i + 1))
  case $i in 1) label=wrong-key ;; 2) label=expired ;; 3) label="Bearer abc" ;; 4) label=HS256 ;; 5) label="HS256 with public key as secret" ;; 6) label=other-iss ;; esac
  req "bad$i" "$RECOMMEND" -H "Authorization: Bearer $t"
  check "$label -> 401 GATEWAY_INVALID_TOKEN envelope" sh -c "[ \"\$(cat '$WORK/bad$i.status')\" = 401 ] && [ \"\$(jq -r .code '$WORK/bad$i.body')\" = 401 ] && [ \"\$(jq -r .result.errorCode '$WORK/bad$i.body')\" = GATEWAY_INVALID_TOKEN ]"
  check "$label -> WWW-Authenticate: Bearer" header_is "bad$i" WWW-Authenticate Bearer
done

# --- bbox 조회는 비로그인 허용, place 오류는 그대로 전달 ---
req bbox "$GW/api/v1/places?bbox=$BBOX&limit=10"
check "bbox search without token -> 200" status_is bbox 200
req gw_bad_bbox "$GW/api/v1/places?bbox=abc"
req direct_bad_bbox "$PLACE/api/v1/places?bbox=abc"
check "bbox=abc -> 400 PLACE_INVALID_BBOX" sh -c "[ \"\$(cat '$WORK/gw_bad_bbox.status')\" = 400 ] && [ \"\$(jq -r .result.errorCode '$WORK/gw_bad_bbox.body')\" = PLACE_INVALID_BBOX ]"
check "bbox=abc: identical to direct place response" same_body gw_bad_bbox direct_bad_bbox

# --- 내부/미정의 경로는 404 봉투 ---
req nf1 -X POST "$GW/internal/v1/rank" -H 'Content-Type: application/json' -d '{"candidateIds":[1]}'
req nf2 "$GW/health/ready"
req nf3 "$GW/nope"
for n in nf1 nf2 nf3; do
  case $n in nf1) label="POST /internal/v1/rank" ;; nf2) label="GET /health/ready" ;; nf3) label="GET /nope" ;; esac
  check "$label -> 404 GATEWAY_NOT_FOUND envelope" sh -c "[ \"\$(cat '$WORK/$n.status')\" = 404 ] && [ \"\$(jq -r .code '$WORK/$n.body')\" = 404 ] && [ \"\$(jq -r .result.errorCode '$WORK/$n.body')\" = GATEWAY_NOT_FOUND ]"
done

# --- X-Request-Id ---
RID="gw-smoke-$(date +%s)-$$"
req rid "$RECOMMEND" -H "X-Request-Id: $RID"
check "X-Request-Id echoed" header_is rid X-Request-Id "$RID"
UUID='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
check "no X-Request-Id -> UUID in response" header_matches anon_rec X-Request-Id "$UUID"
check "401 response has X-Request-Id" header_matches bad3 X-Request-Id "$UUID"
check "404 response has X-Request-Id" header_matches nf3 X-Request-Id "$UUID"

# --- JSON 로그 (spec/features/infra-json-logging.md): gateway 요청 완료 로그, 민감정보 없음, 서비스 간 requestId ---
svc_log_has() { compose logs --no-log-prefix "$1" 2>/dev/null | grep -qF "\"requestId\":\"$2\""; }
gw_log_has_no_secrets() {
  ! compose logs --no-log-prefix gateway 2>/dev/null | grep -qi 'authorization' \
    && ! compose logs --no-log-prefix gateway 2>/dev/null | grep -qF "$DEV"
}
LOG_RID="gw-smoke-log-$(date +%s)-$$"
req logreq "$RECOMMEND" -H "Authorization: Bearer $DEV" -H "X-Request-Id: $LOG_RID"
sleep 1
compose logs --no-log-prefix gateway 2>/dev/null | grep -F "\"requestId\":\"$LOG_RID\"" | tail -1 > "$WORK/gwlog.json"
check "gateway log: JSON request completed with method/path/status/durationMs/userId" \
  jq -e --arg rid "$LOG_RID" --arg uid "$ALS_USER" \
  '.service == "gateway" and .message == "request completed" and .requestId == $rid and .method == "GET"
   and .path == "/api/v1/places/recommend" and .status == 200 and (.durationMs | type) == "number" and .userId == $uid' \
  "$WORK/gwlog.json"
check "gateway log requestId == response X-Request-Id" header_is logreq X-Request-Id "$LOG_RID"
check "gateway logs contain no authorization header or token" gw_log_has_no_secrets
for svc in gateway place; do
  check "requestId $LOG_RID appears in $svc logs" svc_log_has "$svc" "$LOG_RID"
done
check "engine=taste: requestId $LOG_RID does not reach recommend" sh -c "! docker compose --project-directory '$ROOT' --env-file '$ROOT/.env.dev' logs --no-log-prefix recommend 2>/dev/null | grep -qF '\"requestId\":\"$LOG_RID\"'"

# gateway 로그 userId 는 post-function 이 주입한 값만: 조기 종료(404)에서 클라이언트 X-User-Id(두 번 보내도)는 기록 안 됨
SPOOF_RID="gw-smoke-spoof-$(date +%s)-$$"
curl -s -o /dev/null "$GW/nope" -H "X-Request-Id: $SPOOF_RID" -H 'X-User-Id: 777' -H 'X-User-Id: 888'
sleep 1
compose logs --no-log-prefix gateway 2>/dev/null | grep -F "\"requestId\":\"$SPOOF_RID\"" | tail -1 > "$WORK/gwspoof.json"
check "gateway log: client X-User-Id on 404 is not logged as userId" \
  jq -e '.status == 404 and (has("userId") | not)' "$WORK/gwspoof.json"
check "gateway log values are scalars (no arrays/objects)" \
  jq -e -s 'length == 2 and all(.[]; [.[] | type] | all(. != "array" and . != "object"))' "$WORK/gwspoof.json" "$WORK/gwlog.json"

# engine=taste 는 recommend 를 부르지 않는다: recommend 를 pause 해도 같은 추천이 바로 나오고 폴백 로그가 없다
FB_RID="gw-smoke-fb-$(date +%s)-$$"
touch "$WORK.paused"
compose pause recommend >/dev/null 2>&1
req paused_rec "$RECOMMEND" -H "Authorization: Bearer $TOKEN" -H "X-Request-Id: $FB_RID"
compose unpause recommend >/dev/null 2>&1
rm -f "$WORK.paused"
check "recommend paused -> PORK user still preference" jq_is paused_rec .result.strategy preference
check "recommend paused -> same items as before" sh -c "[ \"\$(jq -c '[.result.items[].id]' '$WORK/paused_rec.body')\" = \"\$(jq -c '[.result.items[].id]' '$WORK/pref_rec.body')\" ]"
sleep 1
no_place_fallback_log() {
  ! compose logs --no-log-prefix --since 2m place 2>/dev/null | grep -F "\"requestId\":\"$FB_RID\"" | grep -qF '"message":"recommend rank failed"'
}
check "place log has no 'recommend rank failed' for $FB_RID" no_place_fallback_log

# --- 지도 페이지 (spec/features/web-map-page.md "서빙") ---
req map_index "$GW/map/"
check "GET /map/ -> 200 text/html" sh -c "[ \"\$(cat '$WORK/map_index.status')\" = 200 ] && tr -d '\r' < '$WORK/map_index.headers' | grep -qi '^content-type: text/html'"
check "GET /map/ body loads config.js and app.js" sh -c "grep -q 'src=\"config.js\"' '$WORK/map_index.body' && grep -q 'src=\"app.js\"' '$WORK/map_index.body'"
req map_app "$GW/map/app.js"
check "app.js has the Naver Maps script URL (browser loads it directly)" grep -qF 'https://oapi.map.naver.com/openapi/v3/maps.js?ncpKeyId=' "$WORK/map_app.body"
check "no Kong/nginx route proxies oapi.map.naver.com" sh -c "! grep -qi 'naver' '$ROOT/gateway/kong.yml.tmpl' '$ROOT/web/nginx.conf'"
req map_root "$GW/"
check "GET / -> still 404 GATEWAY_NOT_FOUND (catch-all)" jq_is map_root .result.errorCode GATEWAY_NOT_FOUND
req map_prefix "$GW/mapx"
check "GET /mapx -> 404 GATEWAY_NOT_FOUND (not routed to web)" jq_is map_prefix .result.errorCode GATEWAY_NOT_FOUND
curl -s --path-as-is -o "$WORK/trav1.body" "$GW/map/../../etc/passwd"
curl -s --path-as-is -o "$WORK/trav2.body" "$GW/map/%2e%2e/%2e%2e/etc/passwd"
curl -s --path-as-is -o "$WORK/trav3.body" "$GW/map/..%2f..%2fetc/passwd"
check "path traversal under /map/ never reads files outside web/" sh -c "! grep -qs 'root:' '$WORK/trav1.body' '$WORK/trav2.body' '$WORK/trav3.body'"
req map_conf "$GW/map/nginx.conf"
req map_entry "$GW/map/docker-entrypoint.d/40-config.sh"
check "repo-only files (nginx.conf, entrypoint script) -> 404" sh -c "[ \"\$(cat '$WORK/map_conf.status')\" = 404 ] && [ \"\$(cat '$WORK/map_entry.status')\" = 404 ]"
check "git ls-files web has no config.js" sh -c "! git -C '$ROOT' ls-files web | grep -q 'config\.js\$'"
check ".env.example has empty NAVER_MAP_CLIENT_ID= and NAVER_MAP_CLIENT_SECRET=" sh -c \
  "grep -qx 'NAVER_MAP_CLIENT_ID=' '$ROOT/.env.example' && grep -qx 'NAVER_MAP_CLIENT_SECRET=' '$ROOT/.env.example'"
check "docker-compose.yml does not reference NAVER_MAP_CLIENT_SECRET" sh -c "! grep -q NAVER_MAP_CLIENT_SECRET '$ROOT/docker-compose.yml'"
# NAVER_MAP_CLIENT_ID 는 .env.example(빈 값)·docker-compose.yml·web/·iOS 빌드 변수 참조(front, 빈 예시 xcconfig와 Info plist의 $(...))·문서·이 스크립트에만,
# .env.dev 의 실제 값은 저장소 어디에도 없다
naver_id_only_allowed() {
  git -C "$ROOT" grep -l NAVER_MAP_CLIENT_ID \
    | grep -vxE '\.env\.example|docker-compose\.yml|web/.*|front/Config/Secrets\.example\.xcconfig|front/Tastile/Info(-Debug)?\.plist|.*\.md|gateway/smoke\.sh' \
    | grep -q . && return 1
  real=$(grep -E '^NAVER_MAP_CLIENT_(ID|SECRET)=' "$ROOT/.env.dev" 2>/dev/null | cut -d= -f2- | grep -v '^$')
  for v in $real; do git -C "$ROOT" grep -qF "$v" && return 1; done
  return 0
}
check "NAVER_MAP_CLIENT_ID only in allowed files, no real key committed" naver_id_only_allowed

# 시험 키로 web 을 다시 만든다. gateway DNS TTL(5s) 동안 옛 IP 로 갈 수 있어 config.js 를 기다린다
web_with() { # web_with <client id> <secret>
  touch "$WORK.web"
  NAVER_MAP_CLIENT_ID=$1 NAVER_MAP_CLIENT_SECRET=$2 compose --profile app up -d --force-recreate --wait web >/dev/null 2>&1
}
wait_config() { # wait_config <이름> <기대 문자열>
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    req "$1" "$GW/map/config.js"
    grep -qF "$2" "$WORK/$1.body" 2>/dev/null && return 0
    sleep 1
  done
  return 1
}
web_with test-key test-secret
wait_config cfg_key 'naverClientId: "test-key"'
check "NAVER_MAP_CLIENT_ID=test-key -> config.js has test-key" grep -qF 'test-key' "$WORK/cfg_key.body"
check "NAVER_MAP_CLIENT_SECRET=test-secret -> not in config.js" sh -c "! grep -qF test-secret '$WORK/cfg_key.body'"
check "NAVER_MAP_CLIENT_SECRET=test-secret -> not in compose config of web" sh -c \
  "! NAVER_MAP_CLIENT_ID=test-key NAVER_MAP_CLIENT_SECRET=test-secret docker compose --project-directory '$ROOT' --env-file '$ROOT/.env.dev' --profile app config web | grep -qF test-secret"
check "NAVER_MAP_CLIENT_SECRET=test-secret -> not in web container env" sh -c \
  "! docker inspect --format '{{json .Config.Env}}' \$(docker compose --project-directory '$ROOT' --env-file '$ROOT/.env.dev' ps -q web) | grep -qF test-secret"
web_with "" ""
wait_config cfg_empty 'naverClientId: ""'
check "no key -> config.js has naverClientId: \"\"" grep -qF 'naverClientId: ""' "$WORK/cfg_empty.body"
restore_web
rm -f "$WORK.web"

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
