#!/bin/sh
# run.sh 인자 검증 검사 (Docker 없이): sh loadtest/run_test.sh
# PATH 앞에 가짜 docker 를 두고, 잘못된 VU 면 캐시 삭제·k6 호출 전에(= docker 를 한 번도 부르지 않고) exit 2 인지 본다.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/docker" <<SH
#!/bin/sh
echo "\$*" >> "$TMP/calls"
exit 0
SH
chmod +x "$TMP/docker"

failed=0
check() { # 설명, 시나리오, VU
  rm -f "$TMP/calls"
  PATH="$TMP:$PATH" sh "$ROOT/loadtest/run.sh" "$2" "$3" >/dev/null 2>&1
  code=$?
  if [ "$code" = 2 ] && [ ! -e "$TMP/calls" ]; then
    echo "ok   - $1"
  else
    failed=$((failed + 1))
    echo "FAIL - $1 (종료 코드 $code, docker 호출 $( [ -e "$TMP/calls" ] && wc -l < "$TMP/calls" | tr -d ' ' || echo 0)회)"
  fi
}
check "VU 가 숫자가 아니면 exit 2 (tiles: 캐시 삭제 전)" tiles abc
check "VU 가 숫자가 아니면 exit 2 (recommend: 토큰 발급 전)" recommend 3O
check "VU 가 0 이면 exit 2" tiles 0
check "VU 가 음수면 exit 2" recommend -5
check "VU 가 비어 있으면 exit 2" tiles ""
echo "failed $failed"
[ "$failed" = 0 ]
