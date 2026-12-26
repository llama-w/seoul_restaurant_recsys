#!/bin/sh
# compose 정적 검사 (spec/features/infra-runtime-hardening.md "정적 검사 스크립트").
# 컨테이너를 띄우지 않는다: docker compose config 결과(JSON)만 읽는다. Docker 데몬 불필요, compose CLI와 jq만 필요.
#   (a) gateway를 뺀 모든 서비스의 공개 포트 host_ip가 127.0.0.1
#   (b) redis의 /data가 이름 있는 볼륨 redisdata이고 명령에 --appendonly yes가 있다
#   (c) 오래 도는 서비스 전부의 logging.driver가 json-file이고 max-size·max-file이 있다
#   (d) 오래 도는 서비스 전부의 restart가 unless-stopped
# 하나라도 어기면 위반을 출력하고 종료 코드 1.
# 실행: sh infra/compose_check.sh
# 다른 compose 파일(임시 사본 등) 검사: sh infra/compose_check.sh -f <파일> (상대 경로는 저장소 루트 기준으로 해석)
#   또는 COMPOSE_FILE=<파일> sh infra/compose_check.sh
#
# 운영 설정 검사 (spec/features/infra-deploy-vm.md 2절): sh infra/compose_check.sh --prod [-f <기본> -f <override>]
#   docker-compose.yml + docker-compose.prod.yml을 .env.prod.example(빈 값은 더미로 채움)로 합쳐 (b)~(d)에 더해 본다.
#   (a') 127.0.0.1이 아닌 공개 포트는 caddy의 80·443뿐
#   (e) 모든 서비스가 build 없이 image를 쓰고 태그가 있으며 latest가 아니다
#   (f) 관측·부하 서비스(loki, alloy, grafana, prometheus, k6)가 없다
#   (g) 모든 서비스에 mem_limit가 있다
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
# 로그 로테이션·재시작 정책 필수 대상 (일회성 k6는 제외)
LONG_RUNNING="postgres redis auth recommend recommend-worker place gateway web loki alloy prometheus grafana"

prod=false
if [ "${1:-}" = "--prod" ]; then
  prod=true
  shift
  LONG_RUNNING="postgres redis auth recommend recommend-worker place gateway web caddy"
  [ $# -gt 0 ] || set -- -f "$ROOT/docker-compose.yml" -f "$ROOT/docker-compose.prod.yml"
  env_file=$(mktemp)
  trap 'rm -f "$env_file"' EXIT
  sed 's/^\([A-Z_][A-Z_]*\)=$/\1=dummy/' "$ROOT/.env.prod.example" > "$env_file"
  # 배포 스크립트가 넘기는 값이라 견본에는 없다
  export IMAGE_TAG="${IMAGE_TAG-0000000000000000000000000000000000000000}"
else
  env_file="$ROOT/.env.example"
  set -- --profile obs "$@"
fi

config=$(docker compose --project-directory "$ROOT" --env-file "$env_file" \
  --profile app "$@" config --format json) || {
  echo "FAIL - docker compose config 실패"
  exit 1
}

violations=$(printf '%s' "$config" | jq -r --arg long "$LONG_RUNNING" --argjson prod "$prod" '
  .services as $s
  | (
      # (a) 공개 포트는 127.0.0.1에만. 예외: 개발은 gateway, 운영은 caddy의 80·443
      [ $s | to_entries[] | select($prod or .key != "gateway") | .key as $name
        | (.value.ports // [])[]
        | select(($prod and $name == "caddy" and (.published == "80" or .published == "443")) | not)
        | select((.host_ip // "") != "127.0.0.1")
        | "\($name): 포트 \(.published // "?"):\(.target)의 host_ip가 127.0.0.1이 아니다 (\(.host_ip // "모든 인터페이스"))" ]
    + # (b) redis 영속
      ( if ($s.redis == null) then ["redis: 서비스가 없다"]
        else
          ( if any(($s.redis.volumes // [])[]; .type == "volume" and .source == "redisdata" and .target == "/data")
            then [] else ["redis: /data가 이름 있는 볼륨 redisdata가 아니다"] end )
          # `X + Y as $v | Z`는 jq 1.7은 X + (Y as $v | Z), 1.8은 (X + Y) as $v | Z로 읽는다 (CI ubuntu-latest가 1.8).
          # 버전과 상관없이 같게 읽히도록 바인딩 전체를 괄호로 감싼다. command는 배열(compose 정규화)·문자열 모두 받는다
          + ( ( ($s.redis.command // []) | if type == "array" then join(" ") else . end ) as $cmd
              | if ($cmd | test("--appendonly yes")) then [] else ["redis: 명령에 --appendonly yes가 없다"] end )
        end )
    + # (c) 로그 로테이션
      [ $long | split(" ")[] as $name
        | if ($s[$name] == null) then "\($name): 서비스가 없다"
          else $s[$name].logging as $l
            | if ($l == null) then "\($name): logging 설정이 없다"
              elif ($l.driver != "json-file") then "\($name): logging.driver가 json-file이 아니다 (\($l.driver // "없음"))"
              elif (($l.options["max-size"] // "") == "" or ($l.options["max-file"] // "") == "")
                then "\($name): logging.options에 max-size·max-file이 없다"
              else empty end
          end ]
    + # (d) 재시작 정책 (없는 서비스는 (c)가 이미 알린다)
      [ $long | split(" ")[] as $name
        | select($s[$name] != null)
        | select(($s[$name].restart // "") != "unless-stopped")
        | "\($name): restart가 unless-stopped가 아니다 (\($s[$name].restart // "없음"))" ]
    + # (e)~(g) 운영 전용
      ( if ($prod | not) then [] else
          [ $s | to_entries[] | .key as $name | .value as $v
            | ( if $v.build != null then "\($name): build가 남아 있다 (서버는 빌드하지 않는다)" else empty end ),
              ( ($v.image // "") as $image
                | ($image | split("/") | last // "") as $last
                | if $image == "" then "\($name): image가 없다"
                  elif ($last | contains(":") | not) then "\($name): 이미지 태그가 없다 (\($image))"
                  elif ($last | endswith(":latest")) then "\($name): 이미지 태그가 latest다 (\($image))"
                  else empty end ),
              ( if ($name | test("^(loki|alloy|grafana|prometheus|k6)$")) then "\($name): 운영 서버에 띄우지 않는 서비스다" else empty end ),
              ( if $v.mem_limit == null then "\($name): mem_limit가 없다" else empty end ) ]
        end )
    )
  | .[]
') || {
  echo "FAIL - jq 검사 실패"
  exit 1
}

if [ -n "$violations" ]; then
  printf '%s\n' "$violations" | sed 's/^/FAIL - /'
  exit 1
fi
if [ "$prod" = true ]; then
  echo "ok   - 운영 compose 정적 검사 통과"
else
  echo "ok   - compose 정적 검사 통과"
fi
