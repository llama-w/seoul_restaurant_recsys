#!/bin/sh
# bbox_index.sh 인수 조건 검사 (Docker 필요: 전체 기동, 음식점 적재 후): sh loadtest/bbox_index_test.sh
# spec/features/docs-portfolio-metrics.md 인수 조건 1, 2
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
OUT=$(sh "$ROOT/loadtest/bbox_index.sh")
code=$?
echo "$OUT"
failed=0
ok() { echo "ok   - $1"; }
ng() { failed=$((failed + 1)); echo "FAIL - $1"; }

[ "$code" = 0 ] && ok "종료 코드 0" || ng "종료 코드 $code"
rows=$(echo "$OUT" | grep -E '^\| (줌|서울)' )
[ "$(echo "$rows" | grep -c .)" = 6 ] && ok "표 6행" || ng "표 행 수 $(echo "$rows" | grep -c .)"
on=$(echo "$rows" | grep '| 사용 |')
off=$(echo "$rows" | grep '| 미사용 |')
# 서울 전체 화면은 기본 설정에서 bbox 가 거의 모든 행을 덮어 플래너가 Seq Scan 을 고를 수 있다 (스펙 "근거가 약한 부분").
# 줌 15·13 화면은 반드시 인덱스를 써야 하고, 서울 전체는 결과만 알린다.
zoom_on=$(echo "$on" | grep '^| 줌')
[ "$(echo "$zoom_on" | grep -c idx_restaurant_geom)" = 2 ] && ok "인덱스 사용 줌 15·13 행에 idx_restaurant_geom" || ng "인덱스 사용 행: $zoom_on"
echo "$on" | grep '^| 서울' | grep -q idx_restaurant_geom \
  && echo "note - 서울 전체(사용)도 idx_restaurant_geom" \
  || echo "note - 서울 전체(사용)는 플래너가 인덱스 대신 Seq Scan 을 골랐다 (기본 설정 그대로)"
[ "$(echo "$off" | grep -c .)" = 3 ] && ! echo "$off" | grep -q idx_restaurant_geom && ok "인덱스 미사용 3행에 idx_restaurant_geom 없음" || ng "인덱스 미사용 행: $off"
idx=$(compose exec -T postgres psql -U postgres -d place -Atc "SELECT count(*) FROM pg_indexes WHERE indexname = 'idx_restaurant_geom'" | tr -d '\r')
[ "$idx" = 1 ] && ok "실행 후 idx_restaurant_geom 그대로 있음" || ng "idx_restaurant_geom 개수 $idx"
echo "failed $failed"
[ "$failed" = 0 ]
