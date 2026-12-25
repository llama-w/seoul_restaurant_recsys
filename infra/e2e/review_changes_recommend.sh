#!/bin/sh
# 6일차 완료 기준: 리뷰 등록 후 추천이 바뀐다 (spec/features/infra-kafka-events.md "종단 확인",
# 전달 수단은 Redis Streams: spec/features/infra-redis-streams-events.md, 10·11단계).
# 추천은 기본 engine=taste (spec/features/place-taste-recommend.md): 5점 리뷰가 곧바로 취향이 되어 preference 로 바뀐다.
# 이벤트는 그대로 recommend-worker 가 rc.interaction 에 쌓는다 (8~11단계).
# 항목별 ok/FAIL, 하나라도 실패하면 종료 코드 1. 매 실행 새 이메일로 가입하고, 끝나면(중단돼도) 이 실행이 만든
# 계정·리뷰·취향·interaction 을 지우고 리뷰한 음식점의 통계를 다시 계산한다. 그 전부터 있던 행은 건드리지 않는다.
# 타일 캐시(place:tile:*)는 지우지 않는다: 리뷰한 음식점이 담긴 타일은 TTL(10분) 동안 옛 리뷰 수를 보여 줄 수 있다.
# 전제: docker compose --env-file .env.dev --profile app up -d --build --wait, 음식점 적재
# 필요: curl, jq, docker. 실행: sh infra/e2e/review_changes_recommend.sh
# 다른 compose 프로젝트(예: 빈 볼륨 확인용)에 붙을 때는 COMPOSE_PROJECT_NAME=<이름> 을 준다.
set -u

GW=${GATEWAY_URL:-http://localhost:9000}
BBOX=${BBOX:-126.97,37.55,127.00,37.58}
WAIT_SECONDS=${WAIT_SECONDS:-15}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
WORK=$(mktemp -d)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
db_sql() { compose exec -T postgres psql -U postgres -d "$1" -v ON_ERROR_STOP=1 -Atc "$2"; }
rc_sql() { db_sql rc "$1"; }
place_sql() { db_sql place "$1"; }
USER_ID=
EMAIL=
# 리뷰하기 전에 이미 restaurant_stat 행이 있던 음식점 (없던 행은 정리 때 지운다)
STAT_BEFORE=0
# 이 실행이 만든 행만 지운다: 새로 가입한 계정(id 와 이메일이 모두 맞을 때)과 그 계정의 리뷰·취향·interaction
cleanup() {
  case "$USER_ID" in '' | *[!0-9]*) return ;; esac
  place_sql "BEGIN;
    CREATE TEMP TABLE e2e_touched ON COMMIT DROP AS SELECT restaurant_id FROM review WHERE user_id = $USER_ID;
    DELETE FROM review WHERE user_id = $USER_ID;
    DELETE FROM user_food_preference WHERE user_id = $USER_ID;
    UPDATE restaurant_stat s
       SET review_count = (SELECT count(DISTINCT user_id) FROM review r WHERE r.restaurant_id = s.restaurant_id),
           rating_avg = (SELECT round(avg(rating), 2) FROM (SELECT DISTINCT ON (user_id) rating FROM review r
                          WHERE r.restaurant_id = s.restaurant_id ORDER BY user_id, visited_on DESC, id DESC) latest),
           updated_at = now()
     WHERE s.restaurant_id IN (SELECT restaurant_id FROM e2e_touched);
    DELETE FROM restaurant_stat
     WHERE restaurant_id IN (SELECT restaurant_id FROM e2e_touched)
       AND restaurant_id <> ALL ('{$STAT_BEFORE}'::bigint[]) AND review_count = 0;
    COMMIT;" >/dev/null
  rc_sql "DELETE FROM interaction WHERE user_id = $USER_ID" >/dev/null
  db_sql auth "DELETE FROM users WHERE id = $USER_ID AND email = '$EMAIL'" >/dev/null
  echo "     cleaned up user $USER_ID"
}
trap 'cleanup; rm -rf "$WORK"' EXIT
STREAM=place.visit-rating-changed
GROUP=recommend-worker
redis_cli() { compose exec -T redis redis-cli "$@"; }
xlen() { redis_cli XLEN "$STREAM"; }
# XPENDING 요약의 첫 줄 = 그룹의 미확인 엔트리 수
xpending() { redis_cli XPENDING "$STREAM" "$GROUP" | head -1; }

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

# req <이름> <curl 인자...>: 상태는 $WORK/<이름>.status, 본문 .body
req() {
  n=$1
  shift
  curl -s -o "$WORK/$n.body" -w '%{http_code}' "$@" > "$WORK/$n.status"
}
status_is() { [ "$(cat "$WORK/$1.status")" = "$2" ]; }
jq_is() { [ "$(jq -r "$2" "$WORK/$1.body" 2>/dev/null)" = "$3" ]; }
recommend() { req "$1" "$GW/api/v1/places/recommend?bbox=$BBOX&limit=20" -H "Authorization: Bearer $TOKEN"; }
order() { jq -c '[.result.items[].id]' "$WORK/$1.body"; }

# 1. 새 이메일로 가입·로그인 (gateway)
EMAIL="e2e-review-$(date +%s)-$$@example.com"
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
check "2. new user recommend -> 200 popularity" sh -c "[ \"\$(cat '$WORK/before.status')\" = 200 ] && [ \"\$(jq -r .result.strategy '$WORK/before.body')\" = popularity ]"
L0=$(order before)
echo "     L0=$L0"

# 3. L0 에서 음식 목록(FoodCatalog, domain/FoodType.kt)에 있는 소분류의 음식점 4곳을 고른다.
#    앞 3곳에 5점 리뷰를 남기면 그 음식이 취향(+)이 된다. 4번째는 10단계에서 쓴다
#    취향 가게는 20곳 중 최대 14곳(2:1)이라, L0 에 적게 나온 음식부터 고른다 (흔한 음식이면 이미 14곳일 수 있다)
CATALOG_RAW="'I20101','I20102','I20103','I20104','I20105','I20106','I20107','I20108','I20109','I20110','I20111',
  'I20112','I20113','I20201','I20202','I20301','I20302','I20303','I20401','I20402','I21003','I20501','I20599',
  'I21007','I21004','I21005','I21006','I21201','I21001','I21008','I21002','I21103','I21104'"
L0_ARRAY=$(jq -r '[.result.items[].id] | map(tostring) | join(",")' "$WORK/before.body")
CHOSEN=$(place_sql "SELECT id FROM restaurant r WHERE id = ANY ('{$L0_ARRAY}'::bigint[]) AND raw_category IN ($CATALOG_RAW)
  ORDER BY (SELECT count(*) FROM restaurant o WHERE o.id = ANY ('{$L0_ARRAY}'::bigint[]) AND o.raw_category = r.raw_category),
           array_position('{$L0_ARRAY}'::bigint[], id) DESC LIMIT 4")
PICKS=$(echo "$CHOSEN" | head -3)
FOURTH=$(echo "$CHOSEN" | sed -n 4p)
echo "     picks=$(echo $PICKS), fourth=$FOURTH"
check "3. four catalog restaurants found in L0" [ "$(echo "$CHOSEN" | grep -c .)" = 4 ]
CHOSEN_ARRAY=$(echo $CHOSEN | tr ' ' ',')
STAT_BEFORE=$(place_sql "SELECT coalesce(string_agg(restaurant_id::text, ','), '0') FROM restaurant_stat
  WHERE restaurant_id = ANY ('{$CHOSEN_ARRAY}'::bigint[])")
i=0
for id in $PICKS; do
  i=$((i + 1))
  req "review$i" -X POST "$GW/api/v1/places/$id/reviews" -H "Authorization: Bearer $TOKEN" \
    -H 'Content-Type: application/json' -H "X-Request-Id: e2e-review-$$-$i" -d '{"rating":5}'
  check "3. review restaurant $id -> 201" status_is "review$i" 201
done
check "3. three restaurants reviewed" [ "$i" -eq 3 ]
[ "$i" -ge 1 ] || finish
USER_ID=$(jq -r '.result.userId' "$WORK/review1.body")
FIRST=$(echo "$PICKS" | head -1)

# 4~5. 취향은 place 안에서 바로 계산된다 (기다리지 않는다): preference 이고 순서가 바뀌고, 리뷰한 음식이 늘어난다
recommend after
check "5. recommend after reviews -> preference" jq_is after .result.strategy preference
L1=$(order after)
echo "     L1=$L1"
check "5. order changed (L1 != L0)" [ "$L1" != "$L0" ]
# 리뷰한 음식점들의 소분류(= 취향이 된 음식)가 상위 20개에서 늘었다
PICKS_ARRAY=$(echo $PICKS | tr ' ' ',')
liked_count() {
  ids=$(jq -r '[.result.items[].id] | map(tostring) | join(",")' "$WORK/$1.body")
  place_sql "SELECT count(*) FROM restaurant WHERE id = ANY ('{$ids}'::bigint[])
    AND raw_category IN (SELECT raw_category FROM restaurant WHERE id = ANY ('{$PICKS_ARRAY}'::bigint[]))"
}
LIKED0=$(liked_count before)
LIKED1=$(liked_count after)
echo "     reviewed food types in top 20: $LIKED0 -> $LIKED1"
check "5. reviewed food types increased in top 20" [ "$LIKED1" -gt "$LIKED0" ]

# (로그) 첫 리뷰 요청의 X-Request-Id 로 worker 의 'review event applied' 가 정확히 1줄 (spec/features/infra-json-logging.md)
RID1="e2e-review-$$-1"
worker_applied_lines() {
  compose logs --no-log-prefix recommend-worker 2>/dev/null \
    | grep -F "\"requestId\":\"$RID1\"" | grep -cF '"message":"review event applied"'
}
check "log: worker 'review event applied' for requestId $RID1 exactly once" [ "$(worker_applied_lines)" = "1" ]

# 6. 같은 음식점에 옛 날짜 일기를 하나 더 -> 201. 반영 별점(가장 최근 방문)은 그대로라 이벤트가 없다 (8단계가 3행 그대로)
req dup -X POST "$GW/api/v1/places/$FIRST/reviews" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d '{"rating":2,"visitedOn":"2026-01-01"}'
check "6. older diary for the same place -> 201" status_is dup 201

# 7. 토큰 없이 -> 401
req anon -X POST "$GW/api/v1/places/$FIRST/reviews" -H 'Content-Type: application/json' -d '{"rating":4}'
check "7. review without token -> 401 PLACE_AUTH_REQUIRED" sh -c "[ \"\$(cat '$WORK/anon.status')\" = 401 ] && [ \"\$(jq -r .result.errorCode '$WORK/anon.body')\" = PLACE_AUTH_REQUIRED ]"

# 8. rc.interaction 에 이 유저의 REVIEW 3행, event_id 서로 다름
ROWS=$(rc_sql "SELECT count(*), count(DISTINCT event_id) FROM interaction WHERE user_id = $USER_ID AND event_type = 'REVIEW'")
echo "     interaction(user $USER_ID) rows|distinct event_id = $ROWS"
check "8. interaction has 3 REVIEW rows with distinct event_id" [ "$ROWS" = "3|3" ]

# 9. worker 재시작 후에도 3행 (중복 소비 없음)
compose restart recommend-worker >/dev/null 2>&1
sleep 5
ROWS_AFTER=$(rc_sql "SELECT count(*) FROM interaction WHERE user_id = $USER_ID AND event_type = 'REVIEW'")
check "9. after recommend-worker restart still 3 rows" [ "$ROWS_AFTER" = "3" ]

# 10. 이벤트 버퍼: worker 를 멈춘 동안의 리뷰는 스트림에 남았다가 worker 재기동 후 반영된다
compose stop recommend-worker >/dev/null 2>&1
LEN0=$(xlen)
PENDING0=$(xpending)
req review4 -X POST "$GW/api/v1/places/$FOURTH/reviews" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -H "X-Request-Id: e2e-review-$$-4" -d '{"rating":5}'
check "10. review restaurant $FOURTH while worker stopped -> 201" status_is review4 201
LEN1=$(xlen)
PENDING1=$(xpending)
echo "     XLEN $LEN0 -> $LEN1, XPENDING $PENDING0 -> $PENDING1"
check "10. XLEN grew by 1 while worker stopped" [ "$LEN1" -eq $((LEN0 + 1)) ]
check "10. XPENDING unchanged while worker stopped" [ "$PENDING1" = "$PENDING0" ]
compose start recommend-worker >/dev/null 2>&1
waited=0
while :; do
  ROWS4=$(rc_sql "SELECT count(*) FROM interaction WHERE user_id = $USER_ID AND event_type = 'REVIEW'")
  if [ "$ROWS4" = "4" ] || [ "$waited" -ge "$WAIT_SECONDS" ]; then
    break
  fi
  sleep 1
  waited=$((waited + 1))
done
echo "     waited ${waited}s"
check "10. after worker start 4 REVIEW rows (within ${WAIT_SECONDS}s)" [ "$ROWS4" = "4" ]

# 11. 처리가 끝난 뒤 소비자 그룹의 미확인 엔트리 0
check "11. XPENDING $STREAM $GROUP -> 0" [ "$(xpending)" = "0" ]

finish
