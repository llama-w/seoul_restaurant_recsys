#!/bin/sh
# 회원 탈퇴 종단 확인 (spec/features/auth-account-deletion.md, auth-logout-session.md).
# 가입 → 로그아웃 → 리뷰·즐겨찾기·공개 폴더·취향 → 탈퇴 → 세 DB와 Redis에 그 유저의 데이터가 없다.
# 항목별 ok/FAIL, 하나라도 실패하면 종료 코드 1. 매 실행 새 이메일로 가입한다. 탈퇴 전에 중단되면 직접 탈퇴시켜 정리한다.
# 남는 것: 탈퇴한 유저 id(auth 아웃박스, place·rc 의 deleted_user)와 리뷰한 음식점의 restaurant_stat 행(값은 되돌아온다).
# 전제: docker compose --env-file .env.dev --profile app up -d --build --wait, 영업 중인 음식점 1곳 이상
# 필요: curl, jq, docker. 실행: sh infra/e2e/account_deletion.sh
set -u

GW=${GATEWAY_URL:-http://localhost:9000}
WAIT_SECONDS=${WAIT_SECONDS:-15}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
WORK=$(mktemp -d)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
db_sql() { compose exec -T postgres psql -U postgres -d "$1" -v ON_ERROR_STOP=1 -Atc "$2"; }
redis_cli() { compose exec -T redis redis-cli "$@"; }
TOKEN=
DELETED=
cleanup() {
  [ -n "$TOKEN" ] && [ -z "$DELETED" ] && curl -s -o /dev/null -X DELETE "$GW/api/v1/auth/me" -H "Authorization: Bearer $TOKEN"
  rm -rf "$WORK"
}
trap cleanup EXIT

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
finish() {
  echo "passed $pass, failed $fail"
  [ "$fail" -eq 0 ]
  exit $?
}
# req <이름> <메서드> <경로> [curl 인자...]: 상태는 $WORK/<이름>.status, 본문 .body
req() {
  n=$1
  method=$2
  path=$3
  shift 3
  curl -s -o "$WORK/$n.body" -w '%{http_code}' -X "$method" "$GW$path" -H 'Content-Type: application/json' "$@" > "$WORK/$n.status"
}
mine() { req "$@" -H "Authorization: Bearer $TOKEN"; }
status_is() { [ "$(cat "$WORK/$1.status")" = "$2" ]; }
error_is() { status_is "$1" "$2" && [ "$(jq -r .result.errorCode "$WORK/$1.body")" = "$3" ]; }

EMAIL="e2e-delete-$(date +%s)-$$@example.com"
CRED=$(printf '{"email":"%s","password":"pass1234word"}' "$EMAIL")
req signup POST /api/v1/auth/signup -d "$CRED"
check "signup -> 201" status_is signup 201
USER_ID=$(jq -r '.result.id // empty' "$WORK/signup.body")
req login POST /api/v1/auth/login -d "$CRED"
TOKEN=$(jq -r '.result.accessToken // empty' "$WORK/login.body")
[ -n "$USER_ID" ] && [ -n "$TOKEN" ] || finish

# 1. 로그아웃: 액세스 토큰 없이 되고, 그 리프레시 토큰은 401
REFRESH=$(jq '{refreshToken: .result.refreshToken}' "$WORK/login.body")
req logout POST /api/v1/auth/logout -d "$REFRESH"
check "logout without access token -> 200" status_is logout 200
req refresh POST /api/v1/auth/refresh -d "$REFRESH"
check "refresh after logout -> 401 AUTH_INVALID_REFRESH_TOKEN" error_is refresh 401 AUTH_INVALID_REFRESH_TOKEN

# 2. 데이터 만들기
PLACE_ID=$(db_sql place "SELECT id FROM restaurant WHERE is_active ORDER BY id LIMIT 1")
check "an active restaurant exists" [ -n "$PLACE_ID" ]
stat() { db_sql place "SELECT coalesce((SELECT review_count FROM restaurant_stat WHERE restaurant_id = $PLACE_ID), 0)"; }
STAT_BEFORE=$(stat)
mine review POST "/api/v1/places/$PLACE_ID/reviews" -d '{"rating":5}'
check "review -> 201" status_is review 201
mine folder POST /api/v1/places/bookmark-folders -d '{"name":"탈퇴 확인","visibility":"PUBLIC"}'
FOLDER_ID=$(jq -r '.result.id // .result.folderId // empty' "$WORK/folder.body")
mine item PUT "/api/v1/places/bookmark-folders/$FOLDER_ID/places/$PLACE_ID"
check "public folder with a place -> 200" status_is item 200
mine prefs PUT /api/v1/places/preferences -d '{"likes":["SUSHI"],"dislikes":[]}'
check "preferences -> 200" status_is prefs 200
req list GET "/api/v1/places/public-lists/$FOLDER_ID"
check "public list is visible -> 200" status_is list 200

place_rows() {
  db_sql place "SELECT (SELECT count(*) FROM review WHERE user_id = $USER_ID)
    + (SELECT count(*) FROM bookmark WHERE user_id = $USER_ID)
    + (SELECT count(*) FROM bookmark_folder WHERE user_id = $USER_ID)
    + (SELECT count(*) FROM user_food_preference WHERE user_id = $USER_ID)"
}
interactions() { db_sql rc "SELECT count(*) FROM interaction WHERE user_id = $USER_ID"; }
# 서빙 중이거나 직전인 모든 run 에서 이 유저의 벡터 수
vectors() {
  n=0
  for key in $(redis_cli --scan --pattern 'rc:model:*:users'); do
    n=$((n + $(redis_cli HEXISTS "$key" "$USER_ID" </dev/null)))
  done
  echo "$n"
}
wait_until() { # wait_until <함수> <기대값>
  waited=0
  while [ "$($1)" != "$2" ]; do
    [ "$waited" -ge "$WAIT_SECONDS" ] && return 1
    sleep 1
    waited=$((waited + 1))
  done
}
check "place has 4 rows of the user" [ "$(place_rows)" = 4 ]
check "worker stored the review" wait_until interactions 1

# 3. 탈퇴
req anon DELETE /api/v1/auth/me -H "X-User-Id: $USER_ID"
check "delete with spoofed X-User-Id only -> 401 AUTH_AUTH_REQUIRED" error_is anon 401 AUTH_AUTH_REQUIRED
mine withdraw DELETE /api/v1/auth/me
check "delete account -> 200" status_is withdraw 200
status_is withdraw 200 && DELETED=1
req relogin POST /api/v1/auth/login -d "$CRED"
check "login after deletion -> 401 AUTH_INVALID_CREDENTIALS" error_is relogin 401 AUTH_INVALID_CREDENTIALS
check "auth has no user row" [ "$(db_sql auth "SELECT count(*) FROM users WHERE id = $USER_ID")" = 0 ]
check "place rows are gone within ${WAIT_SECONDS}s" wait_until place_rows 0
check "interactions are gone within ${WAIT_SECONDS}s" wait_until interactions 0
check "user vectors are gone within ${WAIT_SECONDS}s" wait_until vectors 0
check "review count is back to $STAT_BEFORE" [ "$(stat)" = "$STAT_BEFORE" ]
req gone GET "/api/v1/places/public-lists/$FOLDER_ID"
check "public list -> 404" status_is gone 404

# 4. 남은 액세스 토큰
mine late POST "/api/v1/places/$PLACE_ID/reviews" -d '{"rating":5}'
check "review with the remaining access token -> 401 PLACE_AUTH_REQUIRED" error_is late 401 PLACE_AUTH_REQUIRED
check "no row came back" [ "$(place_rows)" = 0 ]
for group in place recommend-worker; do
  check "no pending deletion event in group $group" [ "$(redis_cli XPENDING auth.user-deleted $group | head -1)" = 0 ]
done
finish
