#!/bin/sh
# render.sh 검사 (Docker 불필요). 실행: sh gateway/render_test.sh
# 필요: openssl, uv (YAML 파싱에 PyYAML을 일회성으로 받는다)
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fail=0

# 1. 템플릿 + public.pem -> YAML 파싱, rsa_public_key가 PEM과 바이트 단위로 같다
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$WORK/private.pem" 2>/dev/null
openssl pkey -in "$WORK/private.pem" -pubout -out "$WORK/public.pem"

RENDER_ONLY=1 PUBLIC_KEY_PATH="$WORK/public.pem" KONG_TEMPLATE="$HERE/kong.yml.tmpl" \
  KONG_DECLARATIVE_CONFIG="$WORK/kong.yml" sh "$HERE/render.sh"

if uv run --quiet --no-project --with pyyaml python - "$WORK/kong.yml" "$WORK/public.pem" <<'EOF'
import sys
import yaml

config = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
pem = open(sys.argv[2], encoding="utf-8").read()
(consumer,) = [c for c in config["consumers"] if c["username"] == "tastile-auth"]
(secret,) = consumer["jwt_secrets"]
assert secret["rsa_public_key"] == pem, (secret["rsa_public_key"], pem)
EOF
then
  echo "ok   - rendered YAML parses and rsa_public_key equals public.pem"
else
  echo "FAIL - rendered rsa_public_key differs from public.pem"
  fail=1
fi

# 2. public.pem 없음 -> 0이 아닌 종료 코드 + generate_dev_keys 안내
if RENDER_ONLY=1 PUBLIC_KEY_PATH="$WORK/missing.pem" KONG_TEMPLATE="$HERE/kong.yml.tmpl" \
  KONG_DECLARATIVE_CONFIG="$WORK/kong2.yml" sh "$HERE/render.sh" 2>"$WORK/err"; then
  echo "FAIL - render succeeded without public.pem"
  fail=1
elif grep -q generate_dev_keys "$WORK/err"; then
  echo "ok   - missing public.pem fails with guidance"
else
  echo "FAIL - missing public.pem: no guidance in stderr: $(cat "$WORK/err")"
  fail=1
fi

exit $fail
