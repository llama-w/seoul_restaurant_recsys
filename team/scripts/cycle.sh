#!/usr/bin/env bash
# 개발자 ⇄ 테스터 순환을 대신 돌리고 최종 결과만 팀장에게 돌려준다.
# 에이전트끼리 직접 호출하지 않는다 (서로 응답을 기다리다 멈추는 것을 막기 위해 이 스크립트가 중계한다).
#
# 사용: team/scripts/cycle.sh <스펙 경로> <브리프 파일> <작업 폴더> [최대 수정 횟수=3]
#   작업 폴더에 dev-report.md, test-round-<N>.md, cycle.log 가 쌓인다.
#
# 종료 코드
#   0 PASS            테스터 통과 (Minor는 test-round-<N>.md에 남음)
#   2 MAX_ROUNDS      수정 횟수를 다 써도 FAIL
#   3 SPEC_ISSUE      테스터가 결함을 스펙 문제로 분류
#   4 DEV_ESCALATION  개발자가 NEEDS_CONTEXT / BLOCKED
set -euo pipefail
SPEC="${1:?spec}"; BRIEF="${2:?brief}"; DIR="${3:?workdir}"; MAX="${4:-3}"
mkdir -p "$DIR"
DIR="$(cd "$DIR" && pwd)"; BRIEF="$(cd "$(dirname "$BRIEF")" && pwd)/$(basename "$BRIEF")"
DEV_REPORT="$DIR/dev-report.md"; LOG="$DIR/cycle.log"
DISPATCH="$(dirname "$0")/dispatch.sh"

log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$LOG" >&2; }
# 리포트 파일의 'KEY: VALUE' 줄에서 마지막 값을 읽는다
field() { grep -E "^$2:" "$1" 2>/dev/null | tail -1 | sed -E "s/^$2:[[:space:]]*//; s/[[:space:]].*//"; }

DEV_RULES="리포트 파일 $DEV_REPORT 에 쓰고(수정 회차는 끝에 덧붙임), 파일 마지막 줄을 'STATUS: DONE' | 'STATUS: DONE_WITH_CONCERNS' | 'STATUS: NEEDS_CONTEXT' | 'STATUS: BLOCKED' 중 하나로 끝내라. 응답은 한 줄 요약만."
test_rules() { echo "보고서는 $DIR/test-round-$1.md 에 쓰고 첫 줄을 'VERDICT: PASS' | 'VERDICT: FAIL' | 'VERDICT: SPEC_ISSUE' 중 하나로 시작하라. SPEC_ISSUE는 구현이 아니라 스펙 자체가 틀리거나 모순이라 개발자가 고칠 수 없는 경우에만 쓴다. Minor만 있으면 PASS. 응답은 한 줄 요약만."; }

dev_status() {
  local s; s="$(field "$DEV_REPORT" STATUS)"
  case "$s" in
    DONE|DONE_WITH_CONCERNS) log "개발자: $s" ;;
    *) log "개발자 에스컬레이션: ${s:-리포트 없음}"; echo "DEV_ESCALATION $DEV_REPORT"; exit 4 ;;
  esac
}

BASE="$(git rev-parse HEAD)"
log "시작: spec=$SPEC base=${BASE:0:7}"
"$DISPATCH" developer "이전 대화 기억은 무시하고 이 요청만 수행. 브리프 $BRIEF 를 읽고 구현하라 (스펙 $SPEC). 브랜치를 바꾸지 마라. $DEV_RULES" >>"$LOG" 2>&1
dev_status

round=1; FIX_BASE="$BASE"
while :; do
  REPORT="$DIR/test-round-$round.md"
  if [ "$round" -eq 1 ]; then
    SCOPE="커밋 범위 $BASE..HEAD 전체를 스펙 $SPEC 의 인수 조건 기준으로 검증하라. 개발자 리포트: $DEV_REPORT."
  else
    SCOPE="수정 $((round - 1))회차 재검증. 이전 보고서 $DIR/test-round-$((round - 1)).md 의 결함마다 ADDRESSED/NOT ADDRESSED를 판정하고, 수정 범위 $FIX_BASE..HEAD 에서 새로 생긴 결함만 추가로 본다. 스펙: $SPEC."
  fi
  "$DISPATCH" tester "이전 대화 기억은 무시하고 이 요청만 수행. 브랜치를 바꾸지 마라. 코드 수정 금지. $SCOPE $(test_rules "$round")" >>"$LOG" 2>&1
  verdict="$(field "$REPORT" VERDICT)"
  log "테스터 $round회차: ${verdict:-보고서 없음}"
  case "$verdict" in
    PASS) echo "PASS $REPORT"; exit 0 ;;
    SPEC_ISSUE) echo "SPEC_ISSUE $REPORT"; exit 3 ;;
    FAIL) ;;
    *) echo "DEV_ESCALATION 테스터 보고서 형식 오류: $REPORT"; exit 4 ;;
  esac
  if [ "$round" -gt "$MAX" ]; then echo "MAX_ROUNDS $REPORT"; exit 2; fi
  FIX_BASE="$(git rev-parse HEAD)"
  "$DISPATCH" developer "이전 대화 기억은 무시하고 이 요청만 수행. 수정 ${round}회차: 테스터 보고서 $REPORT 의 Critical/Important 결함을 고쳐라 (Minor는 고치지 않는다). 브리프 $BRIEF, 스펙 $SPEC. 브랜치를 바꾸지 마라. 새 테스트가 먼저 실패하는 것을 확인하고 고친 뒤 커밋. $DEV_RULES" >>"$LOG" 2>&1
  dev_status
  round=$((round + 1))
done
