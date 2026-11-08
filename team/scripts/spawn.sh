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

# "| 역할 | CLI | 모델 | 탭 | 비고 |" 표의 데이터 행 → "역할 CLI 모델 탭" (표의 행 순서 유지)
rows() { awk -F'|' '/^## 구성/{on=1;next} /^## /{on=0} on && /^\|/ {gsub(/ /,"",$2);gsub(/ /,"",$3);gsub(/ /,"",$4);gsub(/ /,"",$5); if($2!="" && $2!="역할" && $2 !~ /^-+$/) print $2,$3,$4,$5}' "$MEMBERS"; }

LEAD_TAB="$(herdr pane get "$LEAD" | python3 -c 'import sys,json;print(json.load(sys.stdin)["result"]["pane"]["tab_id"])')"
tab_by_label() { herdr tab list | python3 -c 'import sys,json
for t in json.load(sys.stdin)["result"]["tabs"]:
    if t.get("label")==sys.argv[1]: print(t["tab_id"]); break' "$1"; }
new_tab() { herdr tab create --cwd "$ROOT" --label "$1" | python3 -c 'import sys,json;print(json.load(sys.stdin)["result"]["root_pane"]["pane_id"])'; }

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

# 탭별로, 표의 행 순서대로 왼쪽부터 나란히 놓는다. 팀장 행의 탭은 팀장 패널이 있는 탭이 된다
herdr tab rename "$LEAD_TAB" "$(rows | awk '$1=="lead"{print $4}')" >/dev/null
CUR_TAB=""; LAST=""
while read -r role kind model tab; do
  if [ "$tab" != "$CUR_TAB" ]; then CUR_TAB="$tab"; LAST=""; fi
  if [ "$role" = lead ]; then LAST="$LEAD"; continue; fi
  p="$(pane_of "$role")"
  if [ -n "$p" ]; then echo "$role: 이미 실행 중 (건너뜀)"; LAST="$p"; continue; fi
  if [ -n "$LAST" ]; then
    pane="$(split "$LAST" right)"
  elif [ -n "$(tab_by_label "$tab")" ]; then
    echo "$tab 탭이 이미 있지만 기준 패널을 찾지 못했습니다. 탭을 정리하고 다시 실행하세요." >&2; exit 1
  else
    pane="$(new_tab "$tab")"
  fi
  LAST="$pane"
  start "$role" "$kind" "$model" "$pane"
done < <(rows)
