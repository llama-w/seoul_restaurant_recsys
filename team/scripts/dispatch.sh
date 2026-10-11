#!/usr/bin/env bash
# 역할 에이전트에게 프롬프트를 보내고 끝날 때까지 기다린 뒤 마지막 출력을 보여준다.
# 사용: team/scripts/dispatch.sh <developer|tester> "<프롬프트>"
set -euo pipefail
ROLE="${1:?role}"; PROMPT="${2:?prompt}"
herdr agent prompt "$ROLE" "$PROMPT" --wait --until idle --until blocked
herdr agent read "$ROLE"
