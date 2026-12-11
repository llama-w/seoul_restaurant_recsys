#!/bin/sh
# infra/compose_check.sh 회귀 테스트 (spec/features/infra-runtime-hardening.md "정적 검사" 인수 조건).
# docker-compose.yml의 임시 사본을 바꿔 가며 검사 결과(종료 코드·메시지)를 확인한다. 컨테이너는 띄우지 않는다.
# redis command는 YAML 배열/문자열 두 형태 모두 확인한다.
# jq 1.8에서 `A + B as $x | C`의 해석이 1.7과 달라 CI(ubuntu-latest)에서만 깨진 적이 있다.
#   다른 jq로 돌려 보려면 PATH 앞에 그 jq를 두고 실행한다.
# 실행: sh infra/compose_check_test.sh
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CHECK="$ROOT/infra/compose_check.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fails=0
n=0

# case <이름> <기대 종료 코드> <sed 식> [메시지에 있어야 할 문자열...]
case_() {
  name=$1 want=$2 expr=$3
  shift 3
  n=$((n + 1))
  f="$TMP/case$n.yml"
  sed "$expr" "$ROOT/docker-compose.yml" > "$f"
  # 변이 사본이 원본과 같으면 sed 식이 안 맞은 것이다 (원본을 검사하고 통과로 착각하는 것 방지)
  if [ -n "$expr" ] && cmp -s "$f" "$ROOT/docker-compose.yml"; then
    echo "FAIL - $name (sed 식이 사본을 바꾸지 못했다)"
    fails=$((fails + 1))
    return
  fi
  out=$(sh "$CHECK" -f "$f" 2>&1)
  got=$?
  ok=1
  [ "$got" -eq "$want" ] || ok=0
  for s in "$@"; do
    printf '%s' "$out" | grep -qF -- "$s" || ok=0
  done
  if [ "$ok" -eq 1 ]; then
    echo "ok   - $name"
  else
    echo "FAIL - $name (종료 코드 $got, 기대 $want)"
    printf '%s\n' "$out" | sed 's/^/       /'
    fails=$((fails + 1))
  fi
}

REDIS_CMD='s|^    command: \["redis-server", "--appendonly", "yes", "--appendfsync", "everysec"\]$|'

case_ "원본 통과" 0 ''
case_ "redis command 문자열 형태 통과" 0 "${REDIS_CMD}    command: redis-server --appendonly yes --appendfsync everysec|"
case_ "redis command 배열 형태에서 AOF 빠짐" 1 "${REDIS_CMD}    command: [\"redis-server\", \"--appendfsync\", \"everysec\"]|" redis appendonly
case_ "redis command 문자열 형태에서 AOF 빠짐" 1 "${REDIS_CMD}    command: redis-server --appendfsync everysec|" redis appendonly
case_ "redis command 없음" 1 "/^    command: \[\"redis-server\"/d" redis appendonly
case_ "postgres 포트 모든 인터페이스" 1 's|"127.0.0.1:5432:5432"|"5432:5432"|' postgres 127.0.0.1
case_ "redis 볼륨 빠짐" 1 '/^      - redisdata:\/data$/d' redis
case_ "place logging 빠짐" 1 '/^  place:$/,/logging:/{/logging: \*default-logging/d;}' place
case_ "place restart 빠짐" 1 '/^  place:$/,/restart:/{/^    restart: unless-stopped$/d;}' place restart
case_ "place restart no" 1 '/^  place:$/,/restart:/{s|^    restart: unless-stopped$|    restart: "no"|;}' place restart
case_ "postgres restart always" 1 '/^  postgres:$/,/restart:/{s|^    restart: unless-stopped$|    restart: always|;}' postgres restart

[ "$fails" -eq 0 ] || exit 1
echo "ok   - compose_check 테스트 통과"
