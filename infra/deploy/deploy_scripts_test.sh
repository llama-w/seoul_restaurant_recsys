#!/bin/sh
# infra/deploy/bootstrap.sh, pull-deploy.sh 단위 테스트 (spec/features/infra-deploy-vm.md "스크립트 단위" 인수 조건).
# Docker 없이 돈다: docker·uv·curl·flock 등 외부 명령은 PATH 앞에 둔 가짜 스크립트로 바꾸고 호출을 기록한다.
# 실행: sh infra/deploy/deploy_scripts_test.sh
set -u

SRC=$(cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fails=0
n=0

ok() { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; fails=$((fails + 1)); }

# 가짜 명령을 만든다. 호출은 $LOG 에 "<이름> IMAGE_TAG=<값> <인자>" 로 남는다
fakes() {
  bin=$1
  mkdir -p "$bin"
  for cmd in docker uv curl; do
    cat > "$bin/$cmd" <<FAKE
#!/bin/sh
echo "$cmd IMAGE_TAG=\${IMAGE_TAG:-} PGUSER_ENV=\${POSTGRES_USER:-} PGPW_LEN=\${#POSTGRES_PASSWORD} \$*" >> "\$LOG"
case "$cmd \$*" in
  "docker compose"*" exec "*) echo "\${RESTAURANTS:-0}"; exit 0 ;;
  "docker compose version"*) echo "2.40.3"; exit 0 ;;
  *" up "*) [ -n "\${FAIL_UP:-}" ] && exit 1 ;;
esac
exit 0
FAKE
    chmod +x "$bin/$cmd"
  done
  # loginctl 은 $LINGER(기본 yes)를 돌려준다. systemctl 은 호출만 기록한다
  printf '#!/bin/sh\necho "loginctl $*" >> "$LOG"\necho "${LINGER:-yes}"\n' > "$bin/loginctl"
  printf '#!/bin/sh\necho "systemctl $*" >> "$LOG"\nexit 0\n' > "$bin/systemctl"
  chmod +x "$bin/loginctl" "$bin/systemctl"
  # flock 은 맥에 없다. 잠금은 통과시키고 호출만 기록한다
  printf '#!/bin/sh\necho "flock $*" >> "$LOG"\nexit 0\n' > "$bin/flock"
  chmod +x "$bin/flock"
}

# 새 서버 디렉터리: 스크립트와 견본만 있는 사본
new_root() {
  r="$TMP/root$n"
  mkdir -p "$r/infra/deploy" "$r/seoul_restaurant_recsys_auth"
  cp "$SRC/infra/deploy/bootstrap.sh" "$SRC/infra/deploy/pull-deploy.sh" "$SRC/infra/deploy/compose.sh" "$r/infra/deploy/"
  cp "$SRC/.env.prod.example" "$r/"
  echo "$r"
}

filled_env() {
  sed -e 's/^POSTGRES_PASSWORD=$/POSTGRES_PASSWORD=0123456789abcdef0123456789abcdef/' \
      -e 's/^TASTILE_DOMAIN=$/TASTILE_DOMAIN=example.duckdns.org/' \
      -e 's/^ACME_EMAIL=$/ACME_EMAIL=ops@example.com/' \
      -e 's/^NAVER_MAP_CLIENT_ID=$/NAVER_MAP_CLIENT_ID=naver/' \
      -e 's/^KAKAO_REST_API_KEY=$/KAKAO_REST_API_KEY=k1/' \
      -e 's/^KAKAO_CLIENT_SECRET=$/KAKAO_CLIENT_SECRET=k2/' \
      -e 's|^KAKAO_REDIRECT_URI=$|KAKAO_REDIRECT_URI=https://api.example.duckdns.org/api/v1/auth/kakao/callback|' \
      "$1/.env.prod.example" > "$1/.env.prod"
  chmod 600 "$1/.env.prod"
}

# ---- bootstrap.sh: 비밀값 단계 ----
n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"
out=$(PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" secrets 2>&1); rc=$?
pw=$(sed -n 's/^POSTGRES_PASSWORD=//p' "$R/.env.prod" 2>/dev/null)
mode=$(stat -c %a "$R/.env.prod" 2>/dev/null || stat -f %Lp "$R/.env.prod" 2>/dev/null)
if [ "$rc" -eq 1 ] && [ "$mode" = "600" ] && [ "${#pw}" -ge 32 ] \
   && printf '%s' "$pw" | grep -Eq '^[A-Za-z0-9]+$' \
   && printf '%s' "$out" | grep -q TASTILE_DOMAIN && printf '%s' "$out" | grep -q KAKAO_REST_API_KEY \
   && ! printf '%s' "$out" | grep -q 'POSTGRES_PASSWORD 이'; then
  ok ".env.prod 가 없으면 600 권한으로 만들고 비밀번호를 채운 뒤 빈 필수 값을 나열하고 종료 1"
else
  fail ".env.prod 생성 (rc=$rc mode=$mode pwlen=${#pw}) $out"
fi

n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" secrets > /dev/null 2>&1
pw1=$(sed -n 's/^POSTGRES_PASSWORD=//p' "$R/.env.prod")
PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" secrets > /dev/null 2>&1
pw2=$(sed -n 's/^POSTGRES_PASSWORD=//p' "$R/.env.prod")
[ -n "$pw1" ] && [ "$pw1" = "$pw2" ] && ok "다시 실행해도 이미 만든 비밀번호를 바꾸지 않는다" || fail "비밀번호가 바뀌었다 ($pw1 → $pw2)"

n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"; filled_env "$R"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" secrets > /dev/null 2>&1 && ok "필수 값이 다 차 있으면 비밀값 단계는 종료 0" || fail "필수 값이 다 찬 .env.prod 에서 실패"

n=$((n + 1)); R1=$(new_root); n=$((n + 1)); R2=$(new_root); fakes "$R1/bin"; export LOG="$R1/calls.log"
PATH="$R1/bin:$PATH" sh "$R1/infra/deploy/bootstrap.sh" secrets > /dev/null 2>&1
PATH="$R1/bin:$PATH" sh "$R2/infra/deploy/bootstrap.sh" secrets > /dev/null 2>&1
p1=$(sed -n 's/^POSTGRES_PASSWORD=//p' "$R1/.env.prod"); p2=$(sed -n 's/^POSTGRES_PASSWORD=//p' "$R2/.env.prod")
[ -n "$p1" ] && [ "$p1" != "$p2" ] && ok "새 서버마다 다른 비밀번호를 만든다" || fail "두 서버의 비밀번호가 같다 ($p1)"

# ---- bootstrap.sh: 타이머 단계 ----
n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"; filled_env "$R"
mkdir -p "$R/infra/deploy/systemd"; cp "$SRC"/infra/deploy/systemd/tastile-deploy.* "$R/infra/deploy/systemd/"
out=$(LINGER=no XDG_CONFIG_HOME="$R/xdg" PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" timers 2>&1); rc=$?
if [ "$rc" -eq 1 ] && ! grep -q '^systemctl ' "$LOG" && printf '%s' "$out" | grep -q 'enable-linger'; then
  ok "linger 가 꺼져 있으면 타이머를 켜지 않고 enable-linger 명령을 보여 주며 종료 1"
else fail "linger 꺼짐 (rc=$rc): $out / $(cat "$LOG")"; fi
: > "$LOG"
LINGER=yes XDG_CONFIG_HOME="$R/xdg" PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" timers > /dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] && grep -q '^systemctl --user enable --now tastile-deploy.timer' "$LOG" && [ -f "$R/xdg/systemd/user/tastile-deploy.timer" ]; then
  ok "linger 가 켜져 있으면 user 타이머를 복사하고 켠다"
else fail "linger 켜짐 (rc=$rc): $(cat "$LOG")"; fi

# ---- bootstrap.sh: JWT 키 단계 ----
n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"; filled_env "$R"
mkdir -p "$R/seoul_restaurant_recsys_auth/.keys"; touch "$R/seoul_restaurant_recsys_auth/.keys/private.pem" "$R/seoul_restaurant_recsys_auth/.keys/public.pem"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" keys > /dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] && ! grep -q '^uv ' "$LOG"; then ok "키 파일이 있으면 키 생성 명령(uv)을 부르지 않는다"; else fail "키가 있는데 uv 호출 (rc=$rc): $(cat "$LOG")"; fi

n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"; filled_env "$R"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" keys > /dev/null 2>&1
grep -q '^uv .*scripts.generate_dev_keys' "$LOG" && ok "키 파일이 없으면 generate_dev_keys 를 부른다" || fail "키가 없는데 uv 를 부르지 않았다: $(cat "$LOG")"

# ---- bootstrap.sh: 음식점 적재 단계 ----
n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"; filled_env "$R"
mkdir -p "$R/data/raw"; touch "$R/data/raw/semas_seoul_202609.csv" "$R/data/raw/semas_incheon_202609.csv"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" load > /dev/null 2>&1; rc=$?
line=$(grep '^uv ' "$LOG")
if [ "$rc" -eq 0 ] && printf '%s' "$line" | grep -q 'PGUSER_ENV=postgres PGPW_LEN=32 ' \
   && printf '%s' "$line" | grep -q -- '-m semas' \
   && printf '%s' "$line" | grep -q -- '--file raw/semas_seoul_202609.csv' && printf '%s' "$line" | grep -q -- '--file raw/semas_incheon_202609.csv'; then
  ok "음식점이 0곳이면 CSV 전부를 DB 사용자·비밀번호와 함께 semas 로 적재한다"
else fail "적재 (rc=$rc): $line"; fi

n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"; filled_env "$R"
mkdir -p "$R/data/raw"; touch "$R/data/raw/semas_seoul_202609.csv"
out=$(RESTAURANTS=12 PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" load 2>&1); rc=$?
if [ "$rc" -eq 0 ] && ! grep -q '^uv ' "$LOG" && printf '%s' "$out" | grep -q '건너뛴다'; then ok "음식점이 이미 있으면 적재를 건너뛴다"; else fail "이미 있음 (rc=$rc): $out"; fi

n=$((n + 1)); R=$(new_root); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"; filled_env "$R"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/bootstrap.sh" load > /dev/null 2>&1; rc=$?
if [ "$rc" -eq 1 ] && ! grep -q '^uv ' "$LOG"; then ok "CSV 가 없으면 종료 1"; else fail "CSV 없음 (rc=$rc)"; fi

# ---- pull-deploy.sh ----
# origin 에 main 커밋 2개와 deploy 브랜치(release.env)를 만들고, 서버 사본은 그것을 clone 한 것이다
make_repo() {
  r=$(new_root)
  o="$TMP/origin$n.git"
  git init -q --bare "$o"
  (cd "$r" && git init -q && git config user.email t@t && git config user.name t \
    && git add -A && git commit -q -m one && git branch -M main \
    && echo two > two.txt && git add two.txt && git commit -q -m two \
    && git remote add origin "$o" && git push -q origin main) || exit 1
  OLD=$(git -C "$r" rev-parse HEAD~1)
  NEW=$(git -C "$r" rev-parse HEAD)
  echo "$r"
}
set_release() {
  w="$TMP/rel$n"; rm -rf "$w"; git clone -q "$2" "$w" 2>/dev/null
  (cd "$w" && git config user.email t@t && git config user.name t && git checkout -q --orphan deploy && git rm -rfq --ignore-unmatch . \
    && printf 'IMAGE_TAG=%s\n' "$1" > release.env && git add release.env && git commit -q -m rel && git push -q -f origin deploy) || exit 1
}
pd_setup() {
  n=$((n + 1)); R=$(make_repo); fakes "$R/bin"; export LOG="$R/calls.log"; : > "$LOG"; filled_env "$R"
  OLD=$(git -C "$R" rev-parse HEAD~1); NEW=$(git -C "$R" rev-parse HEAD); ORIGIN="$TMP/origin$n.git"
  mkdir -p "$R/.deploy"
}

pd_setup; echo "$NEW" > "$R/.deploy/current"; set_release "$NEW" "$ORIGIN"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/pull-deploy.sh" > /dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] && ! grep -q '^docker ' "$LOG"; then ok "release.env 의 SHA 가 지금 버전과 같으면 docker 를 부르지 않고 종료 0"; else fail "같은 SHA (rc=$rc): $(cat "$LOG")"; fi

pd_setup; echo "$OLD" > "$R/.deploy/current"; set_release "$NEW" "$ORIGIN"
FAIL_UP=1 PATH="$R/bin:$PATH" sh "$R/infra/deploy/pull-deploy.sh" > /dev/null 2>&1; rc=$?
if [ "$rc" -eq 1 ] && [ "$(cat "$R/.deploy/current")" = "$OLD" ] && [ "$(cat "$R/.deploy/failed" 2>/dev/null)" = "$NEW" ]; then
  ok "up --wait 가 실패하면 종료 1, current 는 그대로, failed 에 새 SHA"
else fail "실패 배포 (rc=$rc current=$(cat "$R/.deploy/current") failed=$(cat "$R/.deploy/failed" 2>/dev/null))"; fi

: > "$LOG"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/pull-deploy.sh" > /dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] && ! grep -q '^docker ' "$LOG"; then ok "failed 와 같은 SHA 는 다시 배포하지 않는다"; else fail "실패한 SHA 를 반복했다 (rc=$rc): $(cat "$LOG")"; fi

pd_setup; echo "$OLD" > "$R/.deploy/current"; set_release "$NEW" "$ORIGIN"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/pull-deploy.sh" > /dev/null 2>&1; rc=$?
head=$(git -C "$R" rev-parse HEAD)
if [ "$rc" -eq 0 ] && [ "$(cat "$R/.deploy/current")" = "$NEW" ] && [ "$(cat "$R/.deploy/previous" 2>/dev/null)" = "$OLD" ] \
   && [ "$head" = "$NEW" ] && [ ! -e "$R/.deploy/failed" ] \
   && grep -q "^docker IMAGE_TAG=$NEW .* compose .* pull" "$LOG" \
   && grep -q "^docker IMAGE_TAG=$NEW .* compose .* up -d --no-build --wait" "$LOG" \
   && grep -q "^curl .*https://api.example.duckdns.org/" "$LOG"; then
  ok "새 SHA 면 checkout → pull → up --wait → 공개 URL 확인 후 current/previous 갱신"
else fail "성공 배포 (rc=$rc head=$head current=$(cat "$R/.deploy/current")): $(cat "$LOG")"; fi

pd_setup; echo "$OLD" > "$R/.deploy/current"; set_release "not-a-sha" "$ORIGIN"
PATH="$R/bin:$PATH" sh "$R/infra/deploy/pull-deploy.sh" > /dev/null 2>&1; rc=$?
if [ "$rc" -eq 1 ] && ! grep -q '^docker ' "$LOG" && [ "$(cat "$R/.deploy/current")" = "$OLD" ]; then ok "release.env 가 40자 SHA 가 아니면 종료 1, docker 를 부르지 않는다"; else fail "잘못된 release.env (rc=$rc): $(cat "$LOG")"; fi

echo "---"
if [ "$fails" -eq 0 ]; then echo "PASS"; exit 0; else echo "FAIL ($fails)"; exit 1; fi
