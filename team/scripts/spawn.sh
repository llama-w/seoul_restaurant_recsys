#!/usr/bin/env bash
# 현재(팀장) 패널 오른쪽에 개발자, 그 아래에 테스터 패널을 만들고 각 역할로 claude를 띄운다.
# 사용: team/scripts/spawn.sh   (herdr 안에서 실행)
set -euo pipefail
LEAD="${HERDR_PANE_ID:?herdr 패널 안에서 실행하세요}"
CWD="$(git rev-parse --show-toplevel)"

split() { herdr pane split "$1" --direction "$2" --cwd "$CWD" | python3 -c 'import sys,json;print(json.load(sys.stdin)["result"]["pane"]["pane_id"])'; }

DEV="$(split "$LEAD" right)"
TEST="$(split "$DEV" down)"

herdr agent start developer --kind claude --pane "$DEV" -- --agent developer
herdr agent start tester --kind claude --pane "$TEST" -- --agent tester
echo "developer=$DEV tester=$TEST"
