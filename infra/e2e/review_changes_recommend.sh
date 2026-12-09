#!/bin/sh
# 6일차 완료 기준: 리뷰 등록 후 추천이 바뀐다 (spec/features/infra-kafka-events.md "종단 확인",
# 전달 수단은 Redis Streams: spec/features/infra-redis-streams-events.md, 10·11단계).
# 항목별 ok/FAIL, 하나라도 실패하면 종료 코드 1. 매 실행 새 이메일로 가입한다.
# 전제: docker compose --env-file .env.dev --profile app up -d --build --wait, 음식점·합성 이벤트 적재, 학습 완료
# 필요: curl, jq, docker. 실행: sh infra/e2e/review_changes_recommend.sh
# 다른 compose 프로젝트(예: 빈 볼륨 확인용)에 붙을 때는 COMPOSE_PROJECT_NAME=<이름> 을 준다.
set -u

GW=${GATEWAY_URL:-http://localhost:9000}
RECOMMEND=${RECOMMEND_URL:-http://localhost:8001}
ALS_USER=${ALS_USER:-1000000}
BBOX=${BBOX:-126.97,37.55,127.00,37.58}
WAIT_SECONDS=${WAIT_SECONDS:-15}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
rc_sql() { compose exec -T postgres psql -U postgres -d rc -Atc "$1"; }
STREAM=place.review-created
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
req login -X POST "$GW/api/v1/auth/login" -H 'Content-Type: application/json' -d "$CRED"
check "1. login via gateway -> 200" status_is login 200
TOKEN=$(jq -r '.result.accessToken // empty' "$WORK/login.body")
[ -n "$TOKEN" ] || finish

# 2. 신규 유저 추천은 popularity, 순서 L0
recommend before
check "2. new user recommend -> 200 popularity" sh -c "[ \"\$(cat '$WORK/before.status')\" = 200 ] && [ \"\$(jq -r .result.strategy '$WORK/before.body')\" = popularity ]"
L0=$(order before)
echo "     L0=$L0"

# 3. 후보 중 학습 모델에 있는 음식점 3곳: 내부 rank 에 후보를 넣어 학습된 합성 유저로 정렬한 상위 3개
CANDIDATES=$(jq -c '{candidateIds: [.result.items[].id]}' "$WORK/before.body")
req rank -X POST "$RECOMMEND/internal/v1/rank" -H "X-User-Id: $ALS_USER" -H 'Content-Type: application/json' -d "$CANDIDATES"
check "3. internal rank for ALS_USER=$ALS_USER -> als" jq_is rank .result.strategy als
PICKS=$(jq -r '.result.rankedIds[:3][]' "$WORK/rank.body" 2>/dev/null)
echo "     picks=$(echo $PICKS)"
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

# 4. 최대 WAIT_SECONDS 초 동안 1초 간격으로 als 가 될 때까지
waited=0
while :; do
  recommend after
  if jq_is after .result.strategy als || [ "$waited" -ge "$WAIT_SECONDS" ]; then
    break
  fi
  sleep 1
  waited=$((waited + 1))
done
echo "     waited ${waited}s"

# 5. als 이고 순서가 바뀜
check "5. recommend after reviews -> als (within ${WAIT_SECONDS}s)" jq_is after .result.strategy als
L1=$(order after)
echo "     L1=$L1"
check "5. order changed (L1 != L0)" [ "$L1" != "$L0" ]

# (로그) 첫 리뷰 요청의 X-Request-Id 로 worker 의 'review event applied' 가 정확히 1줄 (spec/features/infra-json-logging.md)
RID1="e2e-review-$$-1"
worker_applied_lines() {
  compose logs --no-log-prefix recommend-worker 2>/dev/null \
    | grep -F "\"requestId\":\"$RID1\"" | grep -cF '"message":"review event applied"'
}
check "log: worker 'review event applied' for requestId $RID1 exactly once" [ "$(worker_applied_lines)" = "1" ]

# 6. 같은 음식점에 같은 토큰으로 다시 -> 409
req dup -X POST "$GW/api/v1/places/$FIRST/reviews" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d '{"rating":4}'
check "6. duplicate review -> 409 PLACE_REVIEW_DUPLICATE" sh -c "[ \"\$(cat '$WORK/dup.status')\" = 409 ] && [ \"\$(jq -r .result.errorCode '$WORK/dup.body')\" = PLACE_REVIEW_DUPLICATE ]"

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
FOURTH=$(jq -r '.result.rankedIds[3] // empty' "$WORK/rank.body" 2>/dev/null)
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
