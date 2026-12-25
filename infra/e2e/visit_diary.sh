#!/bin/sh
# 맛집 일기 종단 확인 (spec/features/place-visit-diary.md).
# 같은 가게에 일기 2편 → 가게 평균은 최근 방문 → 최근 일기를 지우면 옛 일기로 → 다 지우면 rc 에 rating NULL, 유저 벡터 없음.
# 일기는 항상 비공개: visibility 를 보내도 무시하고, 가게 공개 일기 GET 은 405, 내 일기 목록에는 둘 다 나온다.
# 다녀온 가게 목록은 가게 1개에 방문 수를 세고, placeId 로 그 가게 일기만 거른다.
# 항목별 ok/FAIL, 하나라도 실패하면 종료 코드 1. 매 실행 새 이메일로 가입하고, 끝나면(중단돼도) 이 실행이 만든 계정·일기·interaction 을 지운다.
# 전제: docker compose --env-file .env.dev --profile app up -d --build --wait, 음식점 적재
# 필요: curl, jq, docker. 실행: sh infra/e2e/visit_diary.sh
set -u

GW=${GATEWAY_URL:-http://localhost:9000}
WAIT_SECONDS=${WAIT_SECONDS:-15}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
WORK=$(mktemp -d)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
db_sql() { compose exec -T postgres psql -U postgres -d "$1" -v ON_ERROR_STOP=1 -Atc "$2"; }
USER_ID=
EMAIL=
PLACE=
STAT_BEFORE=no

cleanup() {
  case "$USER_ID" in '' | *[!0-9]*) return ;; esac
  db_sql place "BEGIN;
    DELETE FROM review WHERE user_id = $USER_ID;
    UPDATE restaurant_stat s
       SET review_count = (SELECT count(DISTINCT user_id) FROM review r WHERE r.restaurant_id = s.restaurant_id),
           rating_avg = (SELECT round(avg(rating), 2) FROM (SELECT DISTINCT ON (user_id) rating FROM review r
                          WHERE r.restaurant_id = s.restaurant_id ORDER BY user_id, visited_on DESC, id DESC) latest),
           updated_at = now()
     WHERE s.restaurant_id = ${PLACE:-0};
    $( [ "$STAT_BEFORE" = no ] && echo "DELETE FROM restaurant_stat WHERE restaurant_id = ${PLACE:-0} AND review_count = 0;" )
    COMMIT;" >/dev/null
  db_sql rc "DELETE FROM interaction WHERE user_id = $USER_ID" >/dev/null
  db_sql auth "DELETE FROM users WHERE id = $USER_ID AND email = '$EMAIL'" >/dev/null
  echo "     cleaned up user $USER_ID"
}
trap 'cleanup; rm -rf "$WORK"' EXIT

pass=0
fail=0
check() { name=$1; shift; if "$@"; then pass=$((pass + 1)); echo "ok   - $name"; else fail=$((fail + 1)); echo "FAIL - $name"; fi; }
finish() { echo "passed $pass, failed $fail"; [ "$fail" -eq 0 ]; exit $?; }
req() { n=$1; shift; curl -s -o "$WORK/$n.body" -w '%{http_code}' "$@" > "$WORK/$n.status"; }
status_is() { [ "$(cat "$WORK/$1.status")" = "$2" ]; }
jq_is() { [ "$(jq -r "$2" "$WORK/$1.body" 2>/dev/null)" = "$3" ]; }
auth() { echo "Authorization: Bearer $TOKEN"; }
diary() { # diary <이름> <본문>
  req "$1" -X POST "$GW/api/v1/places/$PLACE/reviews" -H "$(auth)" -H 'Content-Type: application/json' -d "$2"
}
# 이 유저·가게 쌍의 interaction 마지막 REVIEW 의 rating (없으면 빈 문자열, NULL 이면 "null")
last_rc_rating() {
  db_sql rc "SELECT COALESCE(rating::text, 'null') FROM interaction WHERE user_id = $USER_ID AND restaurant_id = $PLACE
             AND event_type = 'REVIEW' ORDER BY occurred_at DESC, id DESC LIMIT 1"
}
wait_rc_rating() { # wait_rc_rating <기대값>
  i=0
  while [ "$i" -lt "$WAIT_SECONDS" ]; do
    [ "$(last_rc_rating)" = "$1" ] && return 0
    sleep 1; i=$((i + 1))
  done
  return 1
}
stat_of() { db_sql place "SELECT review_count || '|' || COALESCE(rating_avg::text, '') FROM restaurant_stat WHERE restaurant_id = $PLACE"; }

# 1. 가입·로그인, 아무도 일기를 쓰지 않은 영업 중인 가게 하나
EMAIL="e2e-diary-$(date +%s)-$$@example.com"
CRED=$(printf '{"email":"%s","password":"pass1234word"}' "$EMAIL")
req signup -X POST "$GW/api/v1/auth/signup" -H 'Content-Type: application/json' -d "$CRED"
check "1. signup -> 201" status_is signup 201
USER_ID=$(jq -r '.result.id // empty' "$WORK/signup.body")
req login -X POST "$GW/api/v1/auth/login" -H 'Content-Type: application/json' -d "$CRED"
TOKEN=$(jq -r '.result.accessToken // empty' "$WORK/login.body")
[ -n "$TOKEN" ] || finish
PLACE=$(db_sql place "SELECT r.id FROM restaurant r WHERE r.is_active AND NOT EXISTS (SELECT 1 FROM review v WHERE v.restaurant_id = r.id) ORDER BY r.id LIMIT 1")
check "1. found a place without diaries" [ -n "$PLACE" ]
[ -n "$PLACE" ] || finish
[ -n "$(db_sql place "SELECT 1 FROM restaurant_stat WHERE restaurant_id = $PLACE")" ] && STAT_BEFORE=yes
TODAY=$(TZ=Asia/Seoul date +%F)

# 2. 옛 날짜 2점(PUBLIC 을 보내도 무시), 오늘 5점
diary old '{"rating":2,"visitedOn":"2026-12-01","visibility":"PUBLIC","content":"처음 왔다"}'
check "2. older diary with visibility=PUBLIC -> 201, no visibility in response" sh -c "[ \"\$(cat '$WORK/old.status')\" = 201 ] && [ \"\$(jq -r '.result|has(\"visibility\")' '$WORK/old.body')\" = false ]"
diary new '{"rating":5}'
check "2. today's diary for the same place -> 201, today" sh -c "[ \"\$(cat '$WORK/new.status')\" = 201 ] && [ \"\$(jq -r .result.visitedOn '$WORK/new.body')\" = $TODAY ]"
NEW_ID=$(jq -r '.result.id' "$WORK/new.body")
OLD_ID=$(jq -r '.result.id' "$WORK/old.body")
check "2. place stat is 1 person, 5.00 (latest visit)" [ "$(stat_of)" = "1|5.00" ]
check "2. rc last REVIEW rating 5 (within ${WAIT_SECONDS}s)" wait_rc_rating 5

# 3. 목록: 가게 공개 일기는 없고(405), 내 일기에는 2편 (최근 먼저)
req pub "$GW/api/v1/places/$PLACE/reviews" -H "$(auth)"
check "3. public diaries are gone -> 405" status_is pub 405
req mine "$GW/api/v1/places/reviews/mine" -H "$(auth)"
check "3. my diaries -> newest first, both" [ "$(jq -r '[.result.items[] | select(.place.id == '"$PLACE"') | .id] | join(",")' "$WORK/mine.body")" = "$NEW_ID,$OLD_ID" ]
req places "$GW/api/v1/places/reviews/mine/places" -H "$(auth)"
check "3. places: two diaries for one place -> 1 item, visitCount 2, latest is today's" jq_is places '[.result.items[] | "\(.place.id):\(.visitCount):\(.latest.id)"] | join(",")' "$PLACE:2:$NEW_ID"
req byplace "$GW/api/v1/places/reviews/mine?placeId=$PLACE" -H "$(auth)"
check "3. placeId filter -> both diaries of that place" jq_is byplace '[.result.items[].id] | join(",")' "$NEW_ID,$OLD_ID"
req otherplace "$GW/api/v1/places/reviews/mine?placeId=$((PLACE + 1))" -H "$(auth)"
check "3. placeId of another place -> empty" jq_is otherplace '.result.items | length' 0

# 4. 한 줄 평가만 바꾸고 visibility 를 보내면 무시하고, 반영 별점은 그대로 (rc 마지막 값 5 유지)
req vis -X PATCH "$GW/api/v1/places/reviews/$NEW_ID" -H "$(auth)" -H 'Content-Type: application/json' -d '{"content":"다시 왔다","visibility":"PUBLIC"}'
check "4. change content, visibility ignored -> 200" sh -c "[ \"\$(cat '$WORK/vis.status')\" = 200 ] && [ \"\$(jq -r '.result|has(\"visibility\")' '$WORK/vis.body')\" = false ]"
ROWS_BEFORE=$(db_sql rc "SELECT count(*) FROM interaction WHERE user_id = $USER_ID")

# 5. 오늘 일기를 지우면 반영 별점은 옛 일기의 2
req del1 -X DELETE "$GW/api/v1/places/reviews/$NEW_ID" -H "$(auth)"
check "5. delete today's diary -> 200 deleted" jq_is del1 .result.deleted true
check "5. place stat back to 2.00" [ "$(stat_of)" = "1|2.00" ]
check "5. rc last REVIEW rating 2 (within ${WAIT_SECONDS}s)" wait_rc_rating 2
check "4. content change added no interaction row" [ "$(db_sql rc "SELECT count(*) FROM interaction WHERE user_id = $USER_ID")" = $((ROWS_BEFORE + 1)) ]
req del1again -X DELETE "$GW/api/v1/places/reviews/$NEW_ID" -H "$(auth)"
check "5. delete again -> 404 PLACE_REVIEW_NOT_FOUND" jq_is del1again .result.errorCode PLACE_REVIEW_NOT_FOUND

# 6. 남은 일기도 지우면 rc 에 rating NULL, 유저 벡터 없음
req del2 -X DELETE "$GW/api/v1/places/reviews/$OLD_ID" -H "$(auth)"
check "6. delete the last diary -> 200" status_is del2 200
req noplaces "$GW/api/v1/places/reviews/mine/places" -H "$(auth)"
check "6. places: no item left" jq_is noplaces '.result.items | length' 0
check "6. place stat 0 people" [ "$(stat_of)" = "0|" ]
check "6. rc last REVIEW rating NULL (within ${WAIT_SECONDS}s)" wait_rc_rating null
# 서빙 중인 모델의 유저 벡터 해시(rc:model:<run>:users)에 이 유저가 없다. 모델이 없으면 벡터도 없다
RUN=$(compose exec -T redis redis-cli GET rc:model:current | tr -d '\r')
VECTOR=0
[ -n "$RUN" ] && VECTOR=$(compose exec -T redis redis-cli HEXISTS "rc:model:$RUN:users" "$USER_ID" | tr -d '\r')
check "6. no user vector left in the serving model" [ "$VECTOR" = 0 ]

finish
