#!/bin/sh
# kong.yml.tmpl의 __RSA_PUBLIC_KEY__ 줄을 public.pem(같은 들여쓰기)으로 바꿔 Kong 설정을 만들고 Kong을 띄운다.
# compose의 gateway entrypoint. RENDER_ONLY=1이면 렌더만 하고 끝낸다 (render_test.sh).
set -eu

TEMPLATE=${KONG_TEMPLATE:-/gateway/kong.yml.tmpl}
PUBLIC_KEY=${PUBLIC_KEY_PATH:-/keys/public.pem}
OUT=${KONG_DECLARATIVE_CONFIG:-/tmp/kong.yml}

if [ ! -f "$PUBLIC_KEY" ] || [ ! -s "$PUBLIC_KEY" ]; then
  echo "render.sh: 공개키 $PUBLIC_KEY 가 없다. 먼저 auth 개발 키를 만든다:" >&2
  echo "  (cd seoul_restaurant_recsys_auth && uv run python -m scripts.generate_dev_keys)" >&2
  exit 1
fi

awk -v key="$PUBLIC_KEY" '
  /^[ ]*__RSA_PUBLIC_KEY__[ ]*$/ {
    match($0, /^[ ]*/)
    indent = substr($0, 1, RLENGTH)
    while ((getline line < key) > 0) print indent line
    close(key)
    found = 1
    next
  }
  { print }
  END { if (!found) { print "render.sh: 템플릿에 __RSA_PUBLIC_KEY__ 자리표시자가 없다" > "/dev/stderr"; exit 1 } }
' "$TEMPLATE" > "$OUT"

if [ -n "${RENDER_ONLY:-}" ]; then
  exit 0
fi

exec /docker-entrypoint.sh kong docker-start
