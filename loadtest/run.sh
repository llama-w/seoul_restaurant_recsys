#!/bin/sh
# k6 실행 래퍼 (spec/features/infra-loadtest-k6.md)
#   sh loadtest/run.sh recommend 30          # 추천, VU 30
#   sh loadtest/run.sh tiles 30              # 타일 캐시 전/후
#   sh loadtest/run.sh recommend 30 vt-on    # testid 에 표시를 붙인다 (recommend-vt-on-MMDD-HHMM)
# 전제: --profile app --profile obs 기동, 음식점·합성 유저 적재, 학습 완료
set -eu
USAGE="usage: run.sh recommend|tiles <VU> [label]"
SCENARIO=${1:-}
VUS=${2:-}
LABEL=${3:-}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }

case "$SCENARIO" in
  recommend | tiles) ;;
  *) echo "run.sh: 시나리오는 recommend 또는 tiles. $USAGE" >&2; exit 2 ;;
esac
# VU 는 1 이상의 정수. 캐시 삭제·토큰 발급·k6 호출 전에 확인한다
case "$VUS" in
  '' | *[!0-9]* | 0*) echo "run.sh: VU 는 1 이상의 정수 (받은 값: '$VUS'). $USAGE" >&2; exit 2 ;;
esac
TESTID="$SCENARIO${LABEL:+-$LABEL}-$(date +%m%d-%H%M)"

if [ "$SCENARIO" = recommend ]; then
  MODEL_RUN_ID=$(sh "$ROOT/loadtest/issue_tokens.sh")
else
  MODEL_RUN_ID=$(compose exec -T redis redis-cli GET rc:model:current | tr -d '\r')
  # 캐시 전/후 비교: 시작 전에 타일 캐시를 비운다 (warmup 에서 채워지는 것은 허용)
  compose exec -T redis sh -c "redis-cli --scan --pattern 'place:tile:v1:*' | xargs -r redis-cli DEL >/dev/null"
fi

# 측정 조건 (결과 JSON 의 conditions)
GIT_SHA=$(git -C "$ROOT" rev-parse --short HEAD)
KONG_WORKERS=$(compose exec -T gateway sh -c 'ps -eo args | grep -c "^nginx: worker"' | tr -d '\r')
RESTAURANTS=$(compose exec -T postgres psql -U postgres -d place -Atc "SELECT count(*) FROM restaurant WHERE is_active" | tr -d '\r')
DOCKER_CPUS=$(docker info --format '{{.NCPU}}')
DOCKER_MEM_GIB=$(docker info --format '{{.MemTotal}}' | awk '{printf "%.1f", $1 / 1073741824}')
PLACE_VIRTUAL_THREADS=$(compose exec -T place printenv PLACE_VIRTUAL_THREADS 2>/dev/null | tr -d '\r' || true)
# place 는 Hikari 풀 크기를 설정하지 않는다 (Spring Boot 기본 maximumPoolSize = 10)
HIKARI_MAX_POOL=10

echo "testid=$TESTID vus=$VUS model=$MODEL_RUN_ID kongWorkers=$KONG_WORKERS restaurants=$RESTAURANTS cpus=$DOCKER_CPUS mem=${DOCKER_MEM_GIB}GiB vt=${PLACE_VIRTUAL_THREADS:-false}"
status=0
compose --profile loadtest run --rm \
  -e TESTID="$TESTID" -e VUS="$VUS" -e GIT_SHA="$GIT_SHA" -e KONG_WORKERS="$KONG_WORKERS" \
  -e RESTAURANTS="$RESTAURANTS" -e MODEL_RUN_ID="$MODEL_RUN_ID" -e DOCKER_CPUS="$DOCKER_CPUS" \
  -e DOCKER_MEM_GIB="$DOCKER_MEM_GIB" -e PLACE_VIRTUAL_THREADS="${PLACE_VIRTUAL_THREADS:-false}" \
  -e HIKARI_MAX_POOL="$HIKARI_MAX_POOL" \
  k6 run --quiet -o experimental-prometheus-rw --tag testid="$TESTID" "/scripts/$SCENARIO.js" || status=$?
echo "결과: loadtest/results/$TESTID.json (k6 종료 코드 $status. 99 는 임계값 실패 표시)"
exit $status
