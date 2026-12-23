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

# ───── 운영 설정 (--prod, spec/features/infra-deploy-vm.md "정적 검사") ─────
# docker-compose.prod.yml의 임시 사본을 기본 compose 위에 얹어 검사한다. env는 .env.prod.example + 더미 값.
PROD="$ROOT/docker-compose.prod.yml"

# report <이름> <기대 종료 코드> <실제 종료 코드> <출력> [메시지에 있어야 할 문자열...]
report() {
  name=$1 want=$2 got=$3 out=$4
  shift 4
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

# prod_case <이름> <sed 식> [메시지에 있어야 할 문자열...]  (모두 종료 코드 1을 기대한다)
prod_case() {
  name=$1 expr=$2
  shift 2
  n=$((n + 1))
  f="$TMP/prod$n.yml"
  sed "$expr" "$PROD" > "$f"
  if cmp -s "$f" "$PROD"; then
    echo "FAIL - $name (sed 식이 사본을 바꾸지 못했다)"
    fails=$((fails + 1))
    return
  fi
  out=$(sh "$CHECK" --prod -f "$ROOT/docker-compose.yml" -f "$f" 2>&1)
  report "$name" 1 $? "$out" "$@"
}

out=$(sh "$CHECK" --prod 2>&1)
report "prod: 원본 통과" 0 $? "$out"

prod_case "prod: gateway ports 초기화 빠짐" '/^    ports: !reset \[\]/d' gateway 9000
prod_case "prod: 앱 이미지 태그 latest" 's|\(tastile-auth\):.*$|\1:latest|' auth latest
prod_case "prod: 앱 이미지 태그 없음" 's|\(tastile-auth\):.*$|\1|' auth 태그
prod_case "prod: 서버에서 빌드" '/^  place:$/,/^    build:/{/^    build: !reset/d;}' place build
prod_case "prod: grafana 켜짐" 's|^services:$|services:\n  grafana:\n    profiles: ["app"]\n    depends_on: !reset []\n    mem_limit: 64m|' grafana
prod_case "prod: place mem_limit 빠짐" '/^  place:$/,/^    mem_limit:/{/^    mem_limit:/d;}' place mem_limit
prod_case "prod: caddy restart 빠짐" '/^  caddy:$/,/^    restart:/{/^    restart:/d;}' caddy restart
prod_case "prod: caddy logging 빠짐" '/^  caddy:$/,/^    logging:/{/^    logging:/d;}' caddy logging
prod_case "prod: caddy가 80·443 밖의 포트 공개" 's|^      - "80:80"$|      - "80:80"\n      - "2019:2019"|' caddy 2019
prod_case "prod: redis AOF 빠짐" 's|"--appendonly", "yes", ||' redis appendonly

# 필수 값이 비면 compose가 거부한다 (셸 환경변수가 --env-file보다 우선한다)
for key in POSTGRES_PASSWORD TASTILE_DOMAIN ACME_EMAIL NAVER_MAP_CLIENT_ID KAKAO_REST_API_KEY KAKAO_CLIENT_SECRET KAKAO_REDIRECT_URI IMAGE_TAG; do
  out=$(env "$key=" sh "$CHECK" --prod 2>&1)
  report "prod: $key 비어 있음" 1 $? "$out" "$key"
done

tracked=$(git -C "$ROOT" ls-files | grep -E '^\.env\.prod$|\.pem$')
report "운영 비밀값·키가 git에 없다" 0 "$([ -z "$tracked" ]; echo $?)" "$tracked"

[ "$fails" -eq 0 ] || exit 1
echo "ok   - compose_check 테스트 통과"
