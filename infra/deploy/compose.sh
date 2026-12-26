#!/bin/sh
# 운영 compose 래퍼 (spec/features/infra-deploy-vm.md 2절). 서버에서는 항상 이 스크립트로 compose를 부른다.
# IMAGE_TAG(커밋 SHA)는 환경변수로 받고, 없으면 마지막으로 배포에 성공한 .deploy/current를 쓴다.
# 실행: sh infra/deploy/compose.sh <compose 명령...>  예: IMAGE_TAG=<SHA> sh infra/deploy/compose.sh up -d --no-build --wait
set -eu

cd "$(dirname "$0")/../.."
if [ -z "${IMAGE_TAG:-}" ] && [ -f .deploy/current ]; then
  IMAGE_TAG=$(cat .deploy/current)
fi
export IMAGE_TAG="${IMAGE_TAG:-}"

exec docker compose -f docker-compose.yml -f docker-compose.prod.yml --env-file .env.prod --profile app "$@"
