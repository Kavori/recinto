#!/usr/bin/env bash
# shellcheck disable=SC2015
# Offline tests for Cryptospace core-pytest: a stub docker records the compose invocation.
#   bash tests/test-core-pytest.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
IN="${1:-$HERE/../lib/core-pytest.in}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }
chk() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }

mkdir -p "$T/real"; ln -s "$T/real" "$T/home"
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
unset CLAUDE_COMPANY SANDBOX_RUNTIME DOCKER_HOST AWS_SECRET_ACCESS_KEY || true
P="$HOME/Documents/projects.nosync"
CS="$P/cryptospace"
MAIN="$CS/repos/backend/core"
WT="$CS/worktrees/core/kyc-level-single-rule"
OTHER="$CS/repos/backend/card-core"
OUTSIDE="$HOME/elsewhere/core"
mkdir -p "$CS/.claude" "$T/bin" "$P" "$HOME"
printf '[user]\n\tname = t\n\temail = t@example.com\n' > "$HOME/.gitconfig"

# minimal local.yml matching the real cookiecutter-django env_file layout
write_compose() {
  cat > "$1/local.yml" <<'Y'
services:
  django:
    build: {context: ., dockerfile: ./compose/local/django/Dockerfile}
    volumes: [".:/app:z"]
    env_file:
      - ./.envs/.local/.django
      - ./.envs/.local/.postgres
      - ./.envs/.local/.web3
  postgres:
    env_file:
      - ./.envs/.local/.postgres
  card-core:
    build:
      context: ../card-core
    env_file:
      - ./.env
      - ../card-core/.env
Y
}

mkrepo() { mkdir -p "$1" && git -C "$1" init -q -b main && git -C "$1" commit -q --allow-empty -m init; }
mkrepo "$MAIN"
git -C "$MAIN" remote add origin "https://gitlab.com/cryptospace-network/backend/core.git"
write_compose "$MAIN"
mkdir -p "$MAIN/.envs/.local" "$OTHER"
# dummy local-dev values only (not real credentials); tests never print them
printf 'DATABASE_URL=postgres://postgres:postgres@postgres:5432/cardholder\nCITADEL_MOCK_MODE=true\n' > "$MAIN/.envs/.local/.django"
printf 'POSTGRES_HOST=postgres\nPOSTGRES_PORT=5432\nPOSTGRES_DB=cardholder\nPOSTGRES_USER=postgres\nPOSTGRES_PASSWORD=postgres\n' > "$MAIN/.envs/.local/.postgres"
: > "$MAIN/.envs/.local/.web3"
git -C "$MAIN" worktree add -q "$WT" -b kyc-level-single-rule
write_compose "$WT"
# worktree has no .envs
MAIN_REAL="$(cd "$MAIN" && pwd -P)"
WT_REAL="$(cd "$WT" && pwd -P)"
mkrepo "$OTHER"
git -C "$OTHER" remote add origin "https://gitlab.com/cryptospace-network/backend/card-core.git"
mkrepo "$OUTSIDE"
git -C "$OUTSIDE" remote add origin "https://gitlab.com/cryptospace-network/backend/core.git"
write_compose "$OUTSIDE"

mkdir -p "$HOME/.claude"
printf '{"companies":{"cryptospace":{"roots":["%s"],"settings":"%s/.claude/settings.json"},"acme":{"roots":["%s/acme"],"settings":"%s/acme/.claude/settings.json"}}}\n' \
  "$CS" "$CS" "$P" "$P" > "$HOME/.claude/company-map.json"
echo '{"sandbox":{}}' > "$CS/.claude/settings.json"

cat > "$T/bin/docker" <<S
#!/bin/bash
{
  printf 'PWD=%s\n' "\$PWD"
  printf 'ARGS'
  printf ' [%s]' "\$@"
  printf '\n'
} > "$T/calls"
# copy the generated compose path (the argument after -f) for inspection of paths, not values
f=""
prev=""
for a in "\$@"; do
  if [ "\$prev" = "-f" ]; then f="\$a"; fi
  prev="\$a"
done
if [ -n "\$f" ] && [ -f "\$f" ]; then cp "\$f" "$T/generated.yml"; fi
exit 0
S
chmod 755 "$T/bin/docker"

W="$T/core-pytest"
GITBIN="$(command -v git)"
PYBIN="$(command -v python3)"
MAP="$HOME/.claude/company-map.json"
sed -e "s|@PYTHON@|$PYBIN|g" -e "s|@COMPANY@|cryptospace|g" -e "s|@MAP@|$MAP|g" \
    -e "s|@DOCKER@|$T/bin/docker|g" -e "s|@GIT@|$GITBIN|g" -e "s|@SELF@|$W|g" "$IN" > "$W"
chmod 555 "$W"
grep -q '@[A-Z]*@' "$W" && bad "placeholders left in wrapper" || ok "all placeholders filled"
python3 -m py_compile "$W" && ok "wrapper compiles" || bad "wrapper compiles"

run_w() { CLAUDE_COMPANY=cryptospace HOME="$HOME" "$@" ; }

allow() {
  local name=$1; shift
  rm -f "$T/calls" "$T/generated.yml" "$T/err"
  if (cd "$WT" && run_w "$W" "$@" >"$T/out" 2>"$T/err") && [ -s "$T/calls" ]; then
    ok "allow  $name"
  else
    bad "allow  $name (rc, err=$(tr '\n' ' ' < "$T/err" 2>/dev/null))"
  fi
}

block() {
  local name=$1; shift
  local cwd=${CWD:-$WT}
  rm -f "$T/calls" "$T/err"
  (cd "$cwd" && run_w "$W" "$@" >"$T/out" 2>"$T/err")
  local rc=$?
  if [ "$rc" != 0 ] && [ ! -e "$T/calls" ]; then ok "block  $name"; else bad "block  $name (rc=$rc)"; fi
}

echo "[allowed]"
allow "no args (all tests)"
grep -Fq -- "[--project-directory] [$WT_REAL]" "$T/calls" && ok "uses --project-directory worktree" || bad "uses --project-directory worktree ($(cat "$T/calls"))"
grep -q "\[run\] \[--rm\] \[-T\] \[--no-deps\] \[django\] \[pytest\]" "$T/calls" && ok "compose run --rm -T --no-deps django pytest" || bad "compose run flags ($(cat "$T/calls"))"
# generated compose has absolute env paths to the MAIN checkout, not the worktree
if [ -f "$T/generated.yml" ]; then
  grep -Fq "$MAIN_REAL/.envs/.local/.django" "$T/generated.yml" && ok "django env_file -> main .django" || bad "django env_file -> main .django"
  grep -Fq "$MAIN_REAL/.envs/.local/.postgres" "$T/generated.yml" && ok "postgres env_file -> main .postgres" || bad "postgres env_file -> main .postgres"
  grep -Fq "$MAIN_REAL/.envs/.local/.web3" "$T/generated.yml" && ok "web3 env_file -> main .web3" || bad "web3 env_file -> main .web3"
  ! grep -q "$WT/.envs" "$T/generated.yml" && ok "generated compose has no worktree .envs path" || bad "generated compose has no worktree .envs path"
  # must not contain dummy values from the env files
  ! grep -q 'postgres://' "$T/generated.yml" && ok "generated compose has no env values" || bad "generated compose has no env values"
else
  bad "generated compose was copied for inspection"
fi
# worktree still has no .envs
! test -e "$WT/.envs" && ok "worktree still has no .envs" || bad "worktree still has no .envs"
# cache is 0700
stat_mode="$(stat -c %a "$HOME/.cache/company-isolation/cryptospace/core-pytest" 2>/dev/null || stat -f %Lp "$HOME/.cache/company-isolation/cryptospace/core-pytest")"
[ "$stat_mode" = 700 ] && ok "cache dir mode 0700" || bad "cache dir mode 0700 ($stat_mode)"

allow "pytest path and -k" --reuse-db -k test_foo cardholder/kyc/tests/test_foo.py
grep -q "\[pytest\] \[--reuse-db\] \[-k\] \[test_foo\] \[cardholder/kyc/tests/test_foo.py\]" "$T/calls" && ok "pytest args forwarded" || bad "pytest args forwarded ($(cat "$T/calls"))"

rm -f "$T/calls" "$T/err"
(cd "$MAIN" && run_w "$W" -q >"$T/out" 2>"$T/err") && grep -Fq -- "[--project-directory] [$MAIN_REAL]" "$T/calls" && ok "allow  from main checkout" || bad "allow  from main checkout ($(cat "$T/err" "$T/calls" 2>/dev/null))"

echo "[blocked]"
block "flag --entrypoint" --entrypoint /bin/sh
block "flag -f compose" -f other.yml
block "flag --volume" --volume /:/host
block "path with .." ../secret
block "absolute path" /etc/passwd
block "semicolon-like arg" 'foo;bar'
block "unknown flag" --privileged
block "--tb bad value" --tb html
CWD="$OTHER" block "card-core repo"
CWD="$OUTSIDE" block "core repo outside company roots"
CWD="$CS" block "company folder (not a core checkout)"

# wrong company
rm -f "$T/calls" "$T/err"
(cd "$WT" && CLAUDE_COMPANY=acme HOME="$HOME" "$W" >"$T/out" 2>"$T/err")
if [ $? != 0 ] && [ ! -e "$T/calls" ] && grep -q "CLAUDE_COMPANY" "$T/err"; then ok "block  wrong company"; else bad "block  wrong company"; fi

# missing required env in main
mv "$MAIN/.envs/.local/.django" "$MAIN/.envs/.local/.django.bak"
rm -f "$T/calls"
(cd "$WT" && run_w "$W" >"$T/out" 2>"$T/err")
if [ $? != 0 ] && [ ! -e "$T/calls" ] && grep -q '.envs/.local/.django' "$T/err" && grep -q 'outside the session' "$T/err" && ! grep -q 'postgres://' "$T/err"; then
  ok "block  missing .django explains create-outside-session (no values)"
else
  bad "block  missing .django ($(tr '\n' ' ' < "$T/err"))"
fi
mv "$MAIN/.envs/.local/.django.bak" "$MAIN/.envs/.local/.django"

# SANDBOX_RUNTIME
rm -f "$T/calls"
(cd "$WT" && CLAUDE_COMPANY=cryptospace SANDBOX_RUNTIME=1 HOME="$HOME" "$W" >"$T/out" 2>"$T/err")
if [ $? != 0 ] && [ ! -e "$T/calls" ] && grep -q 'inside the sandbox' "$T/err"; then ok "block  SANDBOX_RUNTIME"; else bad "block  SANDBOX_RUNTIME"; fi

# optional .web3 missing -> empty cache file, still runs
rm "$MAIN/.envs/.local/.web3"
allow "missing optional .web3"
grep -q '\.web3.empty' "$T/generated.yml" && ok "optional .web3 uses empty cache file" || bad "optional .web3 uses empty cache file"

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
