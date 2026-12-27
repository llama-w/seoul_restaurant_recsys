#!/bin/sh
# 서버 자동 배포 (spec/features/infra-deploy-vm.md 4절 "서버"). tastile-deploy.timer 가 2분마다 부른다.
# deploy 브랜치의 release.env(IMAGE_TAG=<커밋 SHA>)를 읽고, 지금 버전과 다르면 그 커밋으로 checkout → pull → up --wait → 공개 URL 확인.
# 성공하면 .deploy/current·previous 를 갱신한다. 실패하면 .deploy/failed 에 SHA를 남기고 종료 1 (같은 SHA를 자동으로 반복하지 않는다).
# 실패해도 자동으로 되돌리지 않는다. 롤백은 GitHub Actions deploy 워크플로의 workflow_dispatch 에 이전 SHA를 넣는다.
# 실행: sh infra/deploy/pull-deploy.sh
#
# NOTE: 이 스크립트는 자기 자신이 들어 있는 저장소를 checkout 한다.
#   셸이 실행 중에 바뀐 파일을 이어 읽지 않도록 본문 전체를 main() 에 넣고 마지막 한 줄에서 부른다.
set -eu

PUBLIC_PATH='/api/v1/places/recommend?bbox=126.97,37.55,127.00,37.58&limit=10'

say() { printf '[pull-deploy] %s\n' "$*"; }
die() { printf '[pull-deploy] 오류: %s\n' "$*" >&2; exit 1; }

env_value() { sed -n "s/^$1=//p" .env.prod | tail -1; }

is_sha() {
  case "$1" in '' | *[!0-9a-f]*) return 1 ;; esac
  [ "${#1}" -eq 40 ]
}

# place 는 healthcheck 가 없어 compose --wait 가 기동 완료를 기다리지 않는다. 마이그레이션이 있으면 기동이 45초를 넘으므로
# 5분(60회 × 5초)까지 기다린다 (2026-12-27 V14 배포가 25초 안에 못 떠 실패로 기록됨. V15 인덱스 빌드는 운영에서 약 2.5~4분)
check_public() {
  curl -fsS -o /dev/null --retry 60 --retry-delay 5 --retry-all-errors "https://api.$1$PUBLIC_PATH"
}

main() {
  cd "$(dirname "$0")/../.."
  mkdir -p .deploy
  exec 9> .deploy/lock
  if ! flock -n 9; then
    say "다른 배포가 진행 중이다. 이번 차례는 건너뛴다"
    return 0
  fi

  git fetch -q --prune origin
  sha=$(git show origin/deploy:release.env 2> /dev/null | sed -n 's/^IMAGE_TAG=//p' | tail -1)
  is_sha "$sha" || die "deploy 브랜치의 release.env 가 40자 커밋 SHA가 아니다: '$sha'"

  current=$(cat .deploy/current 2> /dev/null || true)
  if [ "$sha" = "$current" ]; then
    return 0
  fi
  if [ "$sha" = "$(cat .deploy/failed 2> /dev/null || true)" ]; then
    say "$sha 는 이미 실패했다. 반복하지 않는다 (새 커밋이나 롤백을 기다린다)"
    return 0
  fi
  git cat-file -e "$sha^{commit}" 2> /dev/null || die "저장소에 커밋 $sha 가 없다"

  domain=$(env_value TASTILE_DOMAIN)
  [ -n "$domain" ] || die ".env.prod 에 TASTILE_DOMAIN 이 없다"

  say "배포 시작: ${current:-없음} → $sha"
  git checkout -q --detach "$sha"
  if IMAGE_TAG=$sha sh infra/deploy/compose.sh pull \
    && IMAGE_TAG=$sha sh infra/deploy/compose.sh up -d --no-build --wait --wait-timeout 300 \
    && check_public "$domain"; then
    [ -z "$current" ] || printf '%s\n' "$current" > .deploy/previous
    printf '%s\n' "$sha" > .deploy/current
    rm -f .deploy/failed
    say "배포 완료: $sha"
  else
    printf '%s\n' "$sha" > .deploy/failed
    die "배포 실패: $sha (.deploy/current 는 ${current:-없음} 그대로)"
  fi
}

main "$@"; exit $?
