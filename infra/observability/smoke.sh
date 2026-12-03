#!/bin/sh
# 관측 스택 확인 (spec/features/infra-observability.md "스택"). 실패가 하나라도 있으면 종료 코드 1.
# 전제: docker compose --env-file .env.dev --profile app --profile obs up -d --wait (기동 후 30초쯤 뒤 실행)
# 필요: curl, jq, docker. 실행: sh infra/observability/smoke.sh
# Loki 는 호스트 포트가 없어서 Grafana 의 데이터소스 프록시(/api/datasources/proxy/uid/loki/...)로 묻는다.
set -u

GRAFANA=${GRAFANA_URL:-http://127.0.0.1:3000}
PROM=${PROMETHEUS_URL:-http://127.0.0.1:9090}
GW=${GATEWAY_URL:-http://localhost:9000}
BBOX=${BBOX:-126.97,37.55,127.00,37.58}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
LOKI="$GRAFANA/api/datasources/proxy/uid/loki"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }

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
jqq() { jq -e "$@" >/dev/null; } # jq 조건 검사 (출력 없이 종료 코드만)
http_ok() { [ "$(curl -s -o /dev/null -w '%{http_code}' "$1")" = 200 ]; }
loki_query() { # loki_query <LogQL> <출력 파일>: 최근 10분 범위
  curl -s -G "$LOKI/loki/api/v1/query_range" --data-urlencode "query=$1" \
    --data-urlencode "start=$(( $(date +%s) - 600 ))000000000" --data-urlencode "limit=1000" > "$2"
}

# --- 상태 ---
check "Grafana /api/health 200" http_ok "$GRAFANA/api/health"
# Loki 는 준비된 뒤에도 15초 동안 "Ingester not ready" 503 을 낸다: 최대 30초 기다린다
loki_ready() {
  n=0
  while [ $n -lt 30 ]; do
    http_ok "$LOKI/ready" && return 0
    sleep 1
    n=$((n + 1))
  done
  return 1
}
check "Loki /ready 200 (via Grafana proxy, up to 30s)" loki_ready
check "Prometheus /-/ready 200" http_ok "$PROM/-/ready"
check "dashboard uid tastile provisioned" http_ok "$GRAFANA/api/dashboards/uid/tastile"
curl -s "$GRAFANA/api/datasources" > "$WORK/ds.json"
check "datasources loki and prometheus" jqq '([.[].uid] | index("loki") != null) and ([.[].uid] | index("prometheus") != null)' "$WORK/ds.json"

# --- gateway 요청 1건의 requestId 로 Loki 검색 ---
R="obs-smoke-$(date +%s)-$$"
curl -s -o /dev/null -D "$WORK/h" "$GW/api/v1/places?bbox=$BBOX&limit=5" -H "X-Request-Id: $R"
check "gateway response X-Request-Id is $R" grep -qi "^X-Request-Id: $R" "$WORK/h"
apps=""
i=0
while [ $i -lt 15 ]; do
  loki_query "{env=\"local\"} |= \"$R\"" "$WORK/r.json"
  apps=$(jq -r '[.data.result[].stream.app] | unique | join(",")' "$WORK/r.json" 2>/dev/null)
  case ",$apps," in *,gateway,*) case ",$apps," in *,place,*) break ;; esac ;; esac
  sleep 1
  i=$((i + 1))
done
echo "     apps for $R: $apps (waited ${i}s)"
has_app() { case ",$apps," in *,"$1",*) return 0 ;; esac; return 1; }
check "Loki {env=local} |= R has app=gateway" has_app gateway
check "Loki {env=local} |= R has app=place" has_app place

loki_query "{env=\"local\", app=\"place\"} | json | requestId=\"$R\" | message=\"request completed\"" "$WORK/place.json"
check "place request completed for R: exactly 1 line, status is a number" \
  jqq '[.data.result[].values[]] | length == 1 and ((.[0][1] | fromjson | .status) | type) == "number"' "$WORK/place.json"

# --- 라벨: env, app 외 사용자 라벨 없음 (Loki 자동 라벨 service_name, __stream_shard__ 는 허용) ---
# __stream_shard__: k6 부하처럼 수집량이 많으면 Loki 3 가 스트림을 자동 분할하며 붙인다 (내부 라벨)
curl -s "$LOKI/loki/api/v1/labels" > "$WORK/labels.json"
check "Loki labels are only env, app (+ service_name, __stream_shard__)" \
  jqq '.data - ["env", "app", "service_name", "__stream_shard__"] | length == 0' "$WORK/labels.json"

# --- 바인딩: loki/prometheus/grafana/alloy 는 127.0.0.1 또는 호스트 포트 없음 ---
loopback_only() {
  compose ps --format '{{.Service}} {{.Ports}}' loki alloy prometheus grafana 2>/dev/null \
    | grep -E '(0\.0\.0\.0|\[::\]):[0-9]+->' && return 1
  return 0
}
check "obs services bind only 127.0.0.1 (or no host port)" loopback_only

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
