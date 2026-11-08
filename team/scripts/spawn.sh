#!/usr/bin/env bash
# team/members.md 표를 읽어 탭 1에 팀원 패널을 만들고 각자의 CLI/모델로 띄운다.
# 이미 떠 있는 팀원은 건너뛴다. 팀장(lead)은 이 스크립트를 실행하는 메인 세션이다.
# 사용: team/scripts/spawn.sh   (herdr 안, 팀장 패널에서 실행)
set -euo pipefail
LEAD="${HERDR_PANE_ID:?herdr 패널 안에서 실행하세요}"
ROOT="$(git rev-parse --show-toplevel)"
MEMBERS="$ROOT/team/members.md"

pane_of() { herdr agent get "$1" 2>/dev/null | python3 -c 'import sys,json;print(json.load(sys.stdin)["result"]["agent"]["pane_id"])' 2>/dev/null || true; }
split() { herdr pane split "$1" --direction "$2" --cwd "$ROOT" | python3 -c 'import sys,json;print(json.load(sys.stdin)["result"]["pane"]["pane_id"])'; }

# "| 역할 | CLI | 모델 | 위치 | 비고 |" 표의 데이터 행 → "역할 CLI 모델 위치"
rows() { awk -F'|' '/^## 구성/{on=1;next} /^## /{on=0} on && /^\|/ {gsub(/ /,"",$2);gsub(/ /,"",$3);gsub(/ /,"",$4);gsub(/ /,"",$5); if($2!="" && $2!="역할" && $2 !~ /^-+$/) print $2,$3,$4,$5}' "$MEMBERS"; }

# 오른쪽 열의 맨 아래 팀원 패널 (새 팀원은 그 아래로 쌓는다)
LAST=""
start() {
  local role="$1" kind="$2" model="$3" pane="$4"
  case "$kind" in
    claude) herdr agent start "$role" --kind claude --pane "$pane" -- --agent "$role" --model "$model" >/dev/null ;;
    codex)
      herdr agent start "$role" --kind codex --pane "$pane" -- -m "$model" >/dev/null
      herdr agent prompt "$role" "team/roles/$role.md 를 읽고 그 역할과 규칙을 이 세션 끝까지 따르라. 프로젝트 규칙은 CLAUDE.md와 spec/을 읽는다. 읽었으면 한 줄로 확인만 하라." --wait --until idle >/dev/null ;;
    *) echo "지원하지 않는 CLI: $kind ($role)" >&2; return 1 ;;
  esac
  echo "$role: $kind/$model @ $pane"
}

# 오른쪽 열에 right-1, right-2, ... 순서로 쌓는다. 이미 떠 있는 팀원은 그 자리를 기준점으로만 쓴다
for line in $(rows | awk '$4 ~ /^right-[0-9]+$/ {split($4,a,"-"); print a[2]":"$1":"$2":"$3}' | sort -n); do
  IFS=: read -r _ role kind model <<<"$line"
  p="$(pane_of "$role")"
  if [ -n "$p" ]; then echo "$role: 이미 실행 중 (건너뜀)"; LAST="$p"; continue; fi
  if [ -z "$LAST" ]; then pane="$(split "$LEAD" right)"; else pane="$(split "$LAST" down)"; fi
  LAST="$pane"
  start "$role" "$kind" "$model" "$pane"
done
echo "오른쪽 열 높이가 다르면: herdr pane resize --pane <패널> --direction up|down --amount <비율>"
