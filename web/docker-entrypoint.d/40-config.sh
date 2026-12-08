#!/bin/sh
# nginx 이미지 시작 스크립트: NAVER_MAP_CLIENT_ID 로 /tmp/tastile/config.js 를 만든다 (spec/features/web-map-page.md).
# 키 값은 로그에 남기지 않는다. 키가 없으면 naverClientId: "" (페이지는 지도 없이 목록만).
set -eu

OUT_DIR=${TASTILE_CONFIG_DIR:-/tmp/tastile}
KEY=${NAVER_MAP_CLIENT_ID:-}

# JS 문자열에 그대로 넣으므로 Client ID 형식(영숫자, -, _)만 받는다
case "$KEY" in
  *[!A-Za-z0-9_-]*)
    echo "40-config.sh: NAVER_MAP_CLIENT_ID 에 허용하지 않는 문자가 있어 비운다" >&2
    KEY=""
    ;;
esac

mkdir -p "$OUT_DIR"
printf 'window.TASTILE_CONFIG = { naverClientId: "%s" };\n' "$KEY" > "$OUT_DIR/config.js"
chmod 644 "$OUT_DIR/config.js"
if [ -n "$KEY" ]; then
  echo "40-config.sh: config.js 생성 (네이버 지도 키 있음)"
else
  echo "40-config.sh: config.js 생성 (네이버 지도 키 없음)"
fi
