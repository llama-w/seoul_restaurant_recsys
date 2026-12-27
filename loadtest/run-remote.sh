#!/bin/sh
# 운영 서버 k6 측정 (spec/features/infra-loadtest-prod.md). 읽기(GET)만 보낸다.
#   sh loadtest/run-remote.sh zoom|lists|search|journey <VU 1~20> [label]
# 대상은 BASE_URL (기본 https://api.tastile.duckdns.org). 결과는 loadtest/results/<testid>.json
set -eu
USAGE="usage: run-remote.sh zoom|lists|search|journey <VU 1~20> [label]"
SCENARIO=${1:-}
VUS=${2:-}
LABEL=${3:-}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BASE_URL=${BASE_URL:-https://api.tastile.duckdns.org}
MAX_VUS=20 # 운영 서버(2GB) 보호 상한

case "$SCENARIO" in
  zoom | lists | search | journey) ;;
  *) echo "run-remote.sh: 시나리오는 zoom, lists, search, journey. $USAGE" >&2; exit 2 ;;
esac
case "$VUS" in
  '' | *[!0-9]* | 0*) echo "run-remote.sh: VU 는 1~$MAX_VUS 정수 (받은 값: '$VUS'). $USAGE" >&2; exit 2 ;;
esac
if [ "$VUS" -gt "$MAX_VUS" ]; then
  echo "run-remote.sh: VU 는 운영 보호를 위해 $MAX_VUS 이하 (받은 값: $VUS)" >&2
  exit 2
fi

TESTID="remote-$SCENARIO${LABEL:+-$LABEL}-$(date +%m%d-%H%M)"
GIT_SHA=$(git -C "$ROOT" rev-parse --short HEAD)
echo "testid=$TESTID vus=$VUS base=$BASE_URL"

status=0
docker run --rm \
  -v "$ROOT/loadtest:/scripts:ro" -v "$ROOT/loadtest/results:/results" -w /scripts \
  -e TESTID="$TESTID" -e VUS="$VUS" -e GIT_SHA="$GIT_SHA" -e BASE_URL="$BASE_URL" \
  grafana/k6:1.8.3 run --quiet "/scripts/remote/$SCENARIO.js" || status=$?
echo "결과: loadtest/results/$TESTID.json (k6 종료 코드 $status. 99 는 임계값 실패 표시)"
exit $status
