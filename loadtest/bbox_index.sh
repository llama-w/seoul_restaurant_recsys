#!/bin/sh
# bbox 조회 인덱스 사용/미사용 실행 시간 (spec/features/docs-portfolio-metrics.md 절차 3)
#   sh loadtest/bbox_index.sh
# 전제: postgres 기동, place 음식점 적재. 인덱스를 지우지 않고 세션 설정(enable_indexscan/bitmapscan off)만 바꾼다.
# 쿼리는 place PlacePersistenceAdapter.findActiveInBbox 와 같은 SQL (카테고리 없음, limit 50).
# 조합마다 워밍업 1회 후 EXPLAIN (ANALYZE, BUFFERS) 5회, Execution Time 중앙값과 계획의 스캔 노드를 표로 낸다.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
RUNS=5

# 화면: 서울시청 (126.978, 37.5665) 중심. 줌 15 = 0.02° × 0.012° (k6 추천 화면과 같은 크기), 줌 13 = 가로·세로 4배
SCREENS="줌 15 (0.02°×0.012°)|126.968,37.5605,126.988,37.5725
줌 13 (0.08°×0.048°)|126.938,37.5425,127.018,37.5905
서울 전체 (0.42°×0.29°)|126.76,37.41,127.18,37.70"

query() { # minLng,minLat,maxLng,maxLat
  cat <<SQL
EXPLAIN (ANALYZE, BUFFERS)
SELECT r.id, r.name, r.category_code, ST_Y(r.geom) AS lat, ST_X(r.geom) AS lng,
       COALESCE(s.review_count, 0) AS review_count, s.rating_avg
FROM restaurant r
LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
WHERE r.is_active
  AND r.geom && ST_MakeEnvelope($1, 4326)
  AND (CAST(NULL AS varchar) IS NULL OR r.category_code = NULL)
ORDER BY COALESCE(s.review_count, 0) DESC, r.id ASC
LIMIT 50;
SQL
}

# 한 세션: (미사용이면 SET) → 워밍업 1회 → 측정 RUNS회. 측정 구간 앞에 표시 줄을 찍는다
session_sql() { # bbox, mode(사용|미사용)
  if [ "$2" = 미사용 ]; then
    echo "SET enable_indexscan = off;"
    echo "SET enable_bitmapscan = off;"
  fi
  query "$1"
  i=0
  while [ "$i" -lt "$RUNS" ]; do
    echo "\\echo @@measure"
    query "$1"
    i=$((i + 1))
  done
}

# psql 출력 → "중앙값|스캔 노드(쉼표)|bbox 안 활성 행"
summarize() {
  awk '
    /^@@measure/ { m = 1; next }
    m && /Execution Time:/ { t[++n] = $3 + 0 }
    m && /Scan/ {
      line = $0; sub(/^[ ->]*/, "", line); sub(/  \(cost=.*/, "", line); sub(/ r$/, "", line); sub(/ s$/, "", line)
      if (!(line in seen)) { seen[line] = 1; nodes = nodes (nodes ? ", " : "") line }
    }
    m && /on restaurant r/ && match($0, /rows=[0-9]+ loops/) { rows = substr($0, RSTART + 5, RLENGTH - 11) }
    END {
      for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (t[j] < t[i]) { x = t[i]; t[i] = t[j]; t[j] = x }
      med = n % 2 ? t[(n + 1) / 2] : (t[n / 2] + t[n / 2 + 1]) / 2
      printf "%.3f|%s|%s\n", med, nodes, rows
    }'
}

echo "| 화면 | 인덱스 | Execution Time 중앙값 (ms, ${RUNS}회) | 계획의 스캔 노드 | bbox 안 활성 행 |"
echo "|---|---|---|---|---|"
echo "$SCREENS" | while IFS='|' read -r name bbox; do
  for mode in 사용 미사용; do
    res=$(session_sql "$bbox" "$mode" | compose exec -T postgres psql -U postgres -d place -X -q -v ON_ERROR_STOP=1 -At | summarize)
    med=${res%%|*}
    rest=${res#*|}
    echo "| $name | $mode | $med | ${rest%|*} | ${rest##*|} |"
  done
done
