#!/bin/sh
# run-remote.sh 검사 (Docker·네트워크 없이): sh loadtest/run-remote_test.sh
# 1) 잘못된 인자면 docker 를 한 번도 부르지 않고 exit 2
# 2) 올바른 인자면 grafana/k6 컨테이너로 해당 시나리오를 부른다
# 3) 운영 시나리오(remote/*.js)는 GET 만 보낸다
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
ok() { echo "ok   - $1"; }
ng() { echo "FAIL - $1"; failed=1; }

reject() { # 설명, 인자...
  name=$1; shift
  rm -f "$TMP/calls"
  PATH="$TMP:$PATH" sh "$ROOT/loadtest/run-remote.sh" "$@" >/dev/null 2>&1
  code=$?
  if [ "$code" = 2 ] && [ ! -e "$TMP/calls" ]; then ok "$name"; else ng "$name (exit $code, docker 호출 $( [ -e "$TMP/calls" ] && echo 있음 || echo 없음))"; fi
}

reject "시나리오 없음" 
reject "모르는 시나리오" recommend 3
reject "VU 0" zoom 0
reject "VU 21 (운영 보호 상한 20)" zoom 21
reject "VU 숫자 아님" zoom abc
reject "VU 앞자리 0" zoom 03

for s in zoom lists search journey; do
  rm -f "$TMP/calls"
  PATH="$TMP:$PATH" sh "$ROOT/loadtest/run-remote.sh" "$s" 3 >/dev/null 2>&1
  code=$?
  if [ "$code" = 0 ] && grep -q "grafana/k6:1.8.3" "$TMP/calls" && grep -q "/scripts/remote/$s.js" "$TMP/calls" && grep -q "TESTID=remote-$s-" "$TMP/calls"; then
    ok "$s 3 → k6 컨테이너로 remote/$s.js"
  else
    ng "$s 3 (exit $code): $(cat "$TMP/calls" 2>/dev/null)"
  fi
done

if ls "$ROOT"/loadtest/remote/*.js >/dev/null 2>&1; then
  bad=$(grep -nE 'http\.(post|put|patch|del|request|batch|asyncRequest)\b' "$ROOT"/loadtest/remote/*.js || true)
  if [ -z "$bad" ]; then ok "운영 시나리오는 http.get 만 쓴다"; else ng "GET 외 요청: $bad"; fi
else
  ng "loadtest/remote/*.js 가 없다"
fi

exit $failed
