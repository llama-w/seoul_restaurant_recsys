#!/bin/sh
# 학습된 합성 유저 50명의 개발 토큰을 loadtest/.tokens.json(gitignore)에 쓴다.
# 현재 모델(rc:model:current)의 유저 벡터 키에서 id 를 정렬해 앞 50개를 고른다 (벡터가 있어야 als 경로를 잰다).
# 토큰 TTL 이 15분이라 실행마다 새로 만든다. 출력: 모델 run id
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
compose() { docker compose --project-directory "$ROOT" --env-file "$ROOT/.env.dev" "$@"; }
redis() { compose exec -T redis redis-cli "$@" | tr -d '\r'; }

RUN=$(redis GET rc:model:current)
if [ -z "$RUN" ]; then
  echo "issue_tokens: Redis 에 rc:model:current 가 없다. 학습 먼저 (README '처음부터 추천 호출까지' 4단계: ... run --rm recommend python -m app.adapter.inbound.batch train)" >&2
  exit 1
fi
IDS=$(redis HKEYS "rc:model:$RUN:users" | sort -n | head -50)
if [ -z "$IDS" ]; then
  echo "issue_tokens: rc:model:$RUN:users 가 비어 있다. 학습 먼저" >&2
  exit 1
fi

# 기존 auth 스크립트(scripts.issue_dev_token)를 한 프로세스에서 50번 부른다 (uv 50번보다 빠름)
# shellcheck disable=SC2086
(cd "$ROOT/seoul_restaurant_recsys_auth" && uv run --quiet python - $IDS) > "$ROOT/loadtest/.tokens.json" <<'PY'
import contextlib
import io
import json
import sys

from scripts.issue_dev_token import main

tokens = []
for sub in sys.argv[1:]:
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        main(["--sub", sub])
    tokens.append(buf.getvalue().strip())
print(json.dumps(tokens))
PY
echo "$RUN"
