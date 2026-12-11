#!/bin/sh
# 즐겨찾기 → 추천 변화 (spec/features/place-bookmarks.md "추천에 반영"). gateway 경유.
# 새 유저(취향 없음)는 popularity. 음식 목록에 있는 가게 하나를 즐겨찾기하면 다음 추천이 바로 preference 이고
# 그 음식의 가게가 상위 20개에서 늘어난다. 해제하면 popularity 로 돌아오고 순서도 처음과 같다.
# 항목별 ok/FAIL, 하나라도 실패하면 종료 코드 1. 매 실행 새 이메일로 가입하고, 끝나면(중단돼도) 이 실행이 만든
# 계정과 그 즐겨찾기만 지운다 (id 와 이메일이 모두 맞을 때만). 리뷰·적재·재학습은 하지 않는다.
# 전제: docker compose --env-file .env.dev --profile app up -d --build --wait, 음식점 적재
# 필요: curl, jq, docker. 실행: sh infra/e2e/bookmark_changes_recommend.sh
set -u

GW=${GATEWAY_URL:-http://localhost:9000}
BBOX=${BBOX:-126.97,37.55,127.00,37.58}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
WORK=$(mktemp -d)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
db_sql() { compose exec -T postgres psql -U postgres -d "$1" -v ON_ERROR_STOP=1 -Atc "$2"; }
place_sql() { db_sql place "$1"; }
USER_ID=
EMAIL=
cleanup() {
  case "$USER_ID" in '' | *[!0-9]*) return ;; esac
  place_sql "DELETE FROM bookmark WHERE user_id = $USER_ID" >/dev/null
  db_sql auth "DELETE FROM users WHERE id = $USER_ID AND email = '$EMAIL'" >/dev/null
  echo "     cleaned up user $USER_ID"
}
trap 'cleanup; rm -rf "$WORK"' EXIT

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

req() { # req <이름> <curl 인자...>: 상태는 $WORK/<이름>.status, 본문 .body
  n=$1
  shift
  curl -s -o "$WORK/$n.body" -w '%{http_code}' "$@" > "$WORK/$n.status"
}
status_is() { [ "$(cat "$WORK/$1.status")" = "$2" ]; }
jq_is() { [ "$(jq -r "$2" "$WORK/$1.body" 2>/dev/null)" = "$3" ]; }
recommend() { req "$1" "$GW/api/v1/places/recommend?bbox=$BBOX&limit=20" -H "Authorization: Bearer $TOKEN"; }
order() { jq -c '[.result.items[].id]' "$WORK/$1.body"; }

# 1. 새 이메일로 가입·로그인
EMAIL="e2e-bookmark-$(date +%s)-$$@example.com"
CRED=$(printf '{"email":"%s","password":"pass1234word"}' "$EMAIL")
req signup -X POST "$GW/api/v1/auth/signup" -H 'Content-Type: application/json' -d "$CRED"
check "1. signup via gateway -> 201" status_is signup 201
USER_ID=$(jq -r '.result.id // empty' "$WORK/signup.body")
req login -X POST "$GW/api/v1/auth/login" -H 'Content-Type: application/json' -d "$CRED"
check "1. login via gateway -> 200" status_is login 200
TOKEN=$(jq -r '.result.accessToken // empty' "$WORK/login.body")
[ -n "$TOKEN" ] || finish

# 2. 신규 유저 추천은 popularity, 순서 L0
recommend before
check "2. new user recommend -> popularity" jq_is before .result.strategy popularity
L0=$(order before)

# 3. L0 의 맨 뒤쪽에서 음식 목록(FoodCatalog, domain/FoodType.kt)에 있는 소분류의 가게 하나를 즐겨찾기한다
CATALOG_RAW="'I20101','I20102','I20103','I20104','I20105','I20106','I20107','I20108','I20109','I20110','I20111',
  'I20112','I20113','I20201','I20202','I20301','I20302','I20303','I20401','I20402','I21003','I20501','I20599',
  'I21007','I21004','I21005','I21006','I21201','I21001','I21008','I21002','I21103','I21104'"
L0_ARRAY=$(jq -r '[.result.items[].id] | map(tostring) | join(",")' "$WORK/before.body")
PICK=$(place_sql "SELECT id FROM restaurant WHERE id = ANY ('{$L0_ARRAY}'::bigint[]) AND raw_category IN ($CATALOG_RAW)
  ORDER BY array_position('{$L0_ARRAY}'::bigint[], id) DESC LIMIT 1")
echo "     pick=$PICK"
check "3. a catalog restaurant found in L0" [ -n "$PICK" ]
[ -n "$PICK" ] || finish
req save -X PUT "$GW/api/v1/places/$PICK/bookmark" -H "Authorization: Bearer $TOKEN"
check "3. bookmark $PICK -> 200" status_is save 200
req list "$GW/api/v1/places/bookmarks" -H "Authorization: Bearer $TOKEN"
check "3. bookmarks list has $PICK" jq_is list '[.result.items[].id] | map(tostring) | join(",")' "$PICK"

# 4. 다음 추천이 바로 preference, 그 음식의 가게가 상위 20개에서 늘었다
recommend after
check "4. recommend after bookmark -> preference" jq_is after .result.strategy preference
check "4. order changed" [ "$(order after)" != "$L0" ]
same_food_count() {
  ids=$(jq -r '[.result.items[].id] | map(tostring) | join(",")' "$WORK/$1.body")
  place_sql "SELECT count(*) FROM restaurant WHERE id = ANY ('{$ids}'::bigint[])
    AND raw_category = (SELECT raw_category FROM restaurant WHERE id = $PICK)"
}
C0=$(same_food_count before)
C1=$(same_food_count after)
echo "     bookmarked food type in top 20: $C0 -> $C1"
check "4. bookmarked food type increased in top 20" [ "$C1" -gt "$C0" ]

# 5. 해제하면 popularity 로 돌아오고 순서도 처음과 같다
req unsave -X DELETE "$GW/api/v1/places/$PICK/bookmark" -H "Authorization: Bearer $TOKEN"
check "5. remove bookmark -> 200" status_is unsave 200
recommend removed
check "5. recommend after removal -> popularity" jq_is removed .result.strategy popularity
check "5. order back to L0" [ "$(order removed)" = "$L0" ]

# 6. 토큰 없이 -> 401
req anon -X PUT "$GW/api/v1/places/$PICK/bookmark"
check "6. bookmark without token -> 401 PLACE_AUTH_REQUIRED" sh -c "[ \"\$(cat '$WORK/anon.status')\" = 401 ] && [ \"\$(jq -r .result.errorCode '$WORK/anon.body')\" = PLACE_AUTH_REQUIRED ]"

finish
