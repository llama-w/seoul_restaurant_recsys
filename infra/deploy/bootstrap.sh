#!/bin/sh
# 빈 서버 → 추천까지 (spec/features/infra-deploy-vm.md 3절). 서버의 /srv/tastile 에서 deploy 사용자가 실행한다.
# 다시 실행해도 안전하다: 이미 된 단계는 건너뛴다.
# 실행: sh infra/deploy/bootstrap.sh            (전 단계)
#       sh infra/deploy/bootstrap.sh keys load  (고른 단계만)
# 단계: check secrets dns keys up load timers verify
#
# NOTE: up 단계의 pull-deploy.sh 가 이 저장소를 다른 커밋으로 checkout 한다.
#   셸이 바뀐 파일을 이어 읽지 않도록 본문 전체를 main() 에 넣고 마지막 한 줄에서 부른다.
set -eu

REQUIRED="POSTGRES_USER POSTGRES_PASSWORD TASTILE_DOMAIN ACME_EMAIL NAVER_MAP_CLIENT_ID KAKAO_REST_API_KEY KAKAO_CLIENT_SECRET KAKAO_REDIRECT_URI"
ALL_STEPS="check secrets dns keys up load timers verify"
KEYS=seoul_restaurant_recsys_auth/.keys
PUBLIC_PATH='/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=10'

say() { printf '[bootstrap] %s\n' "$*"; }
die() { printf '[bootstrap] 오류: %s\n' "$*" >&2; exit 1; }

env_value() { sed -n "s/^$1=//p" .env.prod | tail -1; }

# 0 사전 점검: 명령과 compose 버전 (override 의 !reset 태그는 2.24 이상)
step_check() {
  missing=""
  for c in docker git uv jq curl openssl flock; do
    command -v "$c" > /dev/null 2>&1 || missing="$missing $c"
  done
  [ -z "$missing" ] || die "설치되지 않은 명령:$missing"
  v=$(docker compose version --short 2> /dev/null || true)
  v=${v#v}
  major=${v%%.*}
  rest=${v#*.}
  minor=${rest%%.*}
  case "$major$minor" in '' | *[!0-9]*) die "docker compose 버전을 읽지 못했다: '$v'" ;; esac
  if [ "$major" -lt 2 ] || { [ "$major" -eq 2 ] && [ "$minor" -lt 24 ]; }; then
    die "docker compose $v 는 너무 낮다 (2.24 이상)"
  fi
  say "사전 점검 통과 (compose $v)"
}

# 1 비밀값: .env.prod 가 없으면 견본을 복사하고 DB 비밀번호를 채운다. 빈 필수 값이 있으면 이름을 보여 주고 종료 1
step_secrets() {
  if [ ! -f .env.prod ]; then
    pw=$(openssl rand -hex 24)
    (umask 077 && sed "s/^POSTGRES_PASSWORD=\$/POSTGRES_PASSWORD=$pw/" .env.prod.example > .env.prod)
    say ".env.prod 를 만들었다 (POSTGRES_PASSWORD 는 무작위 48자)"
  fi
  chmod 600 .env.prod
  empty=""
  for k in $REQUIRED; do
    [ -n "$(env_value "$k")" ] || empty="$empty $k"
  done
  if [ -n "$empty" ]; then
    say ".env.prod 에 아래 값을 채운 뒤 다시 실행한다:"
    for k in $empty; do say "  $k"; done
    exit 1
  fi
  say "비밀값 확인"
}

# DNS: api.<도메인> 이 이 서버의 공인 IP로 풀리는지 (Caddy 인증서 발급의 전제)
step_dns() {
  domain=$(env_value TASTILE_DOMAIN)
  mine=$(curl -fsS --max-time 10 https://checkip.amazonaws.com | tr -d '[:space:]')
  got=$(getent ahostsv4 "api.$domain" | awk 'NR==1 {print $1}')
  [ -n "$mine" ] && [ "$got" = "$mine" ] || die "api.$domain 이 이 서버($mine)가 아니라 '${got:-없음}' 으로 풀린다"
  say "DNS 확인: api.$domain → $mine"
}

# 2 JWT 키: 기존 개발용 스크립트를 그대로 쓴다 (RSA 2048 PEM 을 만드는 같은 일)
step_keys() {
  if [ -f "$KEYS/private.pem" ] && [ -f "$KEYS/public.pem" ]; then
    say "JWT 키가 이미 있다. 건너뛴다"
    return 0
  fi
  (cd seoul_restaurant_recsys_auth && uv run python -m scripts.generate_dev_keys)
  say "JWT 키를 만들었다"
}

# 3 기동: GHCR 로그인은 사람이 한다 (읽기 전용 토큰은 이 스크립트를 거치지 않는다). 기동은 pull-deploy.sh 와 같은 경로
step_up() {
  cfg="${DOCKER_CONFIG:-$HOME/.docker}/config.json"
  grep -q '"ghcr.io"' "$cfg" 2> /dev/null \
    || die "GHCR 로그인이 없다. 먼저 실행한다: docker login ghcr.io -u <GitHub 사용자> (비밀번호 자리에 read:packages 토큰)"
  sh infra/deploy/pull-deploy.sh
}

# 4 음식점 적재: 운영은 SEMAS 실데이터만 (결정 D6). CSV 는 사람이 data/raw/ 에 scp 로 올린다
step_load() {
  user=$(env_value POSTGRES_USER)
  count=$(sh infra/deploy/compose.sh exec -T postgres psql -U "$user" -d place -tAc 'select count(*) from restaurant' | tr -d '[:space:]')
  case "$count" in '' | *[!0-9]*) die "음식점 행 수를 읽지 못했다: '$count'" ;; esac
  if [ "$count" -gt 0 ]; then
    say "음식점이 이미 ${count}곳 있다. 적재를 건너뛴다"
    return 0
  fi
  set --
  for f in data/raw/semas_*.csv; do
    [ -f "$f" ] && set -- "$@" --file "raw/${f#data/raw/}"
  done
  [ "$#" -gt 0 ] || die "data/raw/semas_*.csv 가 없다. 맥에서 scp 로 올린다"
  # 비밀번호는 cd 전에 읽는다 (.env.prod 는 저장소 루트에 있다)
  password=$(env_value POSTGRES_PASSWORD)
  (cd data && POSTGRES_USER=$user POSTGRES_PASSWORD=$password uv run python -m semas "$@")
}

# 5 타이머: deploy 사용자의 systemd user 타이머 (sudo 불필요, 서버 준비에서 linger 를 켠다). 백업 타이머는 T5 에서 더한다
step_timers() {
  # linger 가 꺼져 있으면 deploy 가 로그아웃할 때 user manager 가 멈추고 타이머도 같이 멈춘다
  me=$(id -un)
  [ "$(loginctl show-user "$me" -p Linger --value 2> /dev/null)" = "yes" ] \
    || die "linger 가 꺼져 있다. 관리자 계정으로 먼저 실행한다: sudo loginctl enable-linger $me"
  dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
  mkdir -p "$dir"
  cp infra/deploy/systemd/tastile-deploy.service infra/deploy/systemd/tastile-deploy.timer "$dir/"
  systemctl --user daemon-reload
  systemctl --user enable --now tastile-deploy.timer
  say "배포 타이머를 켰다"
}

# 6 확인: 공개 추천과 지도
step_verify() {
  domain=$(env_value TASTILE_DOMAIN)
  for p in "$PUBLIC_PATH" /map/; do
    curl -fsS -o /dev/null --retry 10 --retry-delay 6 --retry-all-errors "https://api.$domain$p" || die "https://api.$domain$p 가 200이 아니다"
  done
  say "확인 완료: https://api.$domain"
}

main() {
  cd "$(dirname "$0")/../.."
  # shellcheck disable=SC2086 # 단계 목록을 낱말로 나눈다
  [ "$#" -gt 0 ] || set -- $ALL_STEPS
  for s in "$@"; do
    case " $ALL_STEPS " in *" $s "*) ;; *) die "모르는 단계: $s (가능: $ALL_STEPS)" ;; esac
  done
  for s in "$@"; do "step_$s"; done
}

main "$@"; exit $?
