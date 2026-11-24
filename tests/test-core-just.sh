#!/usr/bin/env bash
# shellcheck disable=SC2015
# Offline tests for Cryptospace core-just: a stub docker records the compose invocations.
#   bash tests/test-core-just.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
IN="${1:-$HERE/../lib/core-just.in}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }

mkdir -p "$T/real"; ln -s "$T/real" "$T/home"
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
unset CLAUDE_COMPANY SANDBOX_RUNTIME DOCKER_HOST CRISOL_FEATURE || true
P="$HOME/Documents/projects.nosync"
CS="$P/cryptospace"
MAIN="$CS/repos/backend/core"
WT="$CS/worktrees/core/kyc-level-single-rule"
OTHER="$CS/repos/backend/card-core"
mkdir -p "$CS/.claude" "$T/bin" "$HOME"
printf '[user]\n\tname = t\n\temail = t@example.com\n' > "$HOME/.gitconfig"

# trimmed copy of backend/core local.yml (same env_file and networks layout)
write_compose() {
  cat > "$1/local.yml" <<'Y'
volumes:
  cardholder_local_postgres_data: { }

services:
  django: &django
    build:
      context: .
      dockerfile: ./compose/local/django/Dockerfile
    image: cardholder_local_django
    depends_on:
      - postgres
      - redis
    volumes:
      - .:/app:z
    env_file:
      - ./.envs/.local/.django
      - ./.envs/.local/.postgres
      - ./.envs/.local/.web3
    networks:
      - cardholder_network

  postgres:
    container_name: cardholder_local_postgres
    env_file:
      - ./.envs/.local/.postgres
    networks:
      - cardholder_network

  card-core:
    build:
      context: ../card-core
    env_file:
      - ./.env
      - ../card-core/.env
    networks:
      - cardholder_network

networks:
  cardholder_network:
    driver: bridge
Y
}

mkrepo() { mkdir -p "$1" && git -C "$1" init -q -b main && git -C "$1" commit -q --allow-empty -m init; }
mkrepo "$MAIN"
git -C "$MAIN" remote add origin "https://gitlab.com/cryptospace-network/backend/core.git"
write_compose "$MAIN"
mkdir -p "$MAIN/docs/api/v4" "$MAIN/.envs/.local"
echo 'openapi: 3.0.3' > "$MAIN/docs/api/v4/openapi.yaml"
git -C "$MAIN" add local.yml docs && git -C "$MAIN" commit -q -m compose
# dummy local-dev values only (not real credentials)
printf 'DATABASE_URL=postgres://dbuser:Sup3rS3cretPw@postgres:5432/cardholder\nDJANGO_SECRET_KEY="dummy-django-secret-0123456789"\nUSE_DOCKER=yes\n' > "$MAIN/.envs/.local/.django"
printf 'POSTGRES_HOST=postgres\nPOSTGRES_USER=dbuser\nPOSTGRES_PASSWORD=Sup3rS3cretPw\n' > "$MAIN/.envs/.local/.postgres"
: > "$MAIN/.envs/.local/.web3"
git -C "$MAIN" worktree add -q "$WT" -b kyc-level-single-rule
MAIN_REAL="$(cd "$MAIN" && pwd -P)"
WT_REAL="$(cd "$WT" && pwd -P)"
mkrepo "$OTHER"
git -C "$OTHER" remote add origin "https://gitlab.com/cryptospace-network/backend/card-core.git"
mkdir -p "$WT/docs/ai/features/kyc-single"

printf '{"companies":{"cryptospace":{"roots":["%s"],"settings":"%s/.claude/settings.json"}}}\n' "$CS" "$CS" > "$HOME/.claude-map.json"
MAP="$HOME/.claude-map.json"

# stub docker: network/inspect answer from flag files; compose records argv, copies the
# generated compose, prints a line holding env values (to test redaction) and exits with $T/rc
cat > "$T/bin/docker" <<S
#!/bin/bash
if [ "\$1" = network ]; then echo "net \$*" >> "$T/stackcalls"; [ -e "$T/net_ok" ] && { echo "\${@: -1}"; exit 0; }; exit 1; fi
if [ "\$1" = inspect ]; then echo "inspect \$*" >> "$T/stackcalls"; [ -e "$T/pg_ok" ] && { echo true; exit 0; }; echo false; exit 0; fi
{ printf 'PWD=%s ARGS' "\$PWD"; printf ' [%s]' "\$@"; printf '\n'; } >> "$T/calls"
prev=""; for a in "\$@"; do [ "\$prev" = "-f" ] && cp "\$a" "$T/generated.yml"; prev="\$a"; done
case " \$* " in *" spectacular "*) [ -e "$T/schema" ] && cp "$T/schema" docs/api/v4/openapi.yaml ;; esac
echo "connecting to postgres://dbuser:Sup3rS3cretPw@postgres:5432/cardholder key=dummy-django-secret-0123456789"
echo "===== 3 passed in 0.10s ====="
exit "\$(cat "$T/rc" 2>/dev/null || echo 0)"
S
chmod 755 "$T/bin/docker"
touch "$T/net_ok" "$T/pg_ok"

W="$T/core-just"
sed -e "s|@PYTHON@|$(command -v python3)|g" -e "s|@COMPANY@|cryptospace|g" -e "s|@MAP@|$MAP|g" \
    -e "s|@DOCKER@|$T/bin/docker|g" -e "s|@GIT@|$(command -v git)|g" -e "s|@SELF@|$W|g" \
    -e "s|@NETWORK@|core_cardholder_network|g" -e "s|@POSTGRES@|cardholder_local_postgres|g" "$IN" > "$W"
chmod 555 "$W"
grep -q '@[A-Z]*@' "$W" && bad "placeholders left in wrapper" || ok "all placeholders filled"
python3 -m py_compile "$W" 2>/dev/null && ok "wrapper compiles" || bad "wrapper compiles"
rm -rf "$T/__pycache__"

run_w() { CLAUDE_COMPANY=cryptospace HOME="$HOME" "$W" "$@"; }

allow() {  # name, expected-container-args (regex on calls), args...
  local name=$1 want=$2; shift 2
  rm -f "$T/calls" "$T/generated.yml" "$T/err"
  if (cd "$WT" && run_w "$@" >"$T/out" 2>"$T/err") && [ -s "$T/calls" ] && grep -q -- "$want" "$T/calls"; then
    ok "allow  $name"
  else
    bad "allow  $name (err=$(tr '\n' ' ' < "$T/err") calls=$(cat "$T/calls" 2>/dev/null))"
  fi
}
block() {
  local name=$1; shift
  local cwd=${CWD:-$WT}
  rm -f "$T/calls" "$T/err"
  (cd "$cwd" && run_w "$@" >"$T/out" 2>"$T/err")
  local rc=$?
  if [ "$rc" != 0 ] && [ ! -e "$T/calls" ]; then ok "block  $name"; else bad "block  $name (rc=$rc)"; fi
}
RUN='\[run\] \[--rm\] \[-T\] \[--no-deps\] \[django\]'

echo "[recipes]"
allow "manage check" "$RUN \[python\] \[./manage.py\] \[check\]\$" manage check
grep -Fq -- "[--project-directory] [$WT_REAL]" "$T/calls" && ok "project directory is the worktree" || bad "project directory is the worktree"
grep -Fq "PWD=$WT_REAL " "$T/calls" && ok "docker runs in the checkout" || bad "docker runs in the checkout"
allow "manage makemigrations --check (adds --dry-run)" "$RUN \[python\] \[./manage.py\] \[makemigrations\] \[--check\] \[--dry-run\]\$" manage makemigrations --check
allow "schema-v4" "\[spectacular\] \[--urlconf\] \[config.api_v4_schema_urls\] \[--custom-settings\] \[config.schema_v4.SPECTACULAR_V4\] \[--format\] \[openapi\] \[--validate\] \[--file\] \[docs/api/v4/openapi.yaml\]\$" schema-v4
allow "pytest full suite (no args)" "$RUN \[pytest\]\$" pytest
allow "pytest with allowlisted args" "$RUN \[pytest\] \[--reuse-db\] \[-x\] \[-k\] \[kyc\] \[cardholder/kyc/tests/test_a.py::test_b\]\$" pytest --reuse-db -x -k kyc cardholder/kyc/tests/test_a.py::test_b

echo "[generated compose]"
G="$T/generated.yml"
grep -Fq "$MAIN_REAL/.envs/.local/.django" "$G" && ok "env_file -> main .django" || bad "env_file -> main .django"
grep -Fq "$MAIN_REAL/.envs/.local/.postgres" "$G" && ok "env_file -> main .postgres" || bad "env_file -> main .postgres"
! grep -q "$WT_REAL/.envs" "$G" && ok "no worktree .envs path" || bad "no worktree .envs path"
! grep -q 'Sup3rS3cretPw' "$G" && ok "generated compose has no env values" || bad "generated compose has no env values"
python3 - "$G" <<'PY' && ok "network is external core_cardholder_network (no driver)" || bad "network is external core_cardholder_network"
import sys; t=open(sys.argv[1]).read()
tail=t[t.rindex("\nnetworks:"):]
assert "external: true" in tail and "name: core_cardholder_network" in tail and "driver" not in tail
PY
! test -e "$WT/.envs" && ok "worktree still has no .envs" || bad "worktree still has no .envs"
m="$(stat -c %a "$HOME/.cache/company-isolation/cryptospace/core-just" 2>/dev/null || stat -f %Lp "$HOME/.cache/company-isolation/cryptospace/core-just")"
[ "$m" = 700 ] && ok "cache dir 0700" || bad "cache dir 0700 ($m)"
grep -q 'net network inspect .*core_cardholder_network' "$T/stackcalls" && ok "checks the network exists" || bad "checks the network exists"
grep -q 'inspect inspect .*cardholder_local_postgres' "$T/stackcalls" && ok "checks postgres is running" || bad "checks postgres is running"

echo "[redaction]"
(cd "$WT" && run_w pytest >"$T/out" 2>&1)
! grep -q 'Sup3rS3cretPw' "$T/out" && ok "password value redacted in output" || bad "password value redacted ($(cat "$T/out"))"
! grep -q 'dummy-django-secret' "$T/out" && ok "secret key value redacted in output" || bad "secret key value redacted"
grep -q '3 passed' "$T/out" && ok "other output kept" || bad "other output kept"

echo "[exit codes]"
echo 1 > "$T/rc"; (cd "$WT" && run_w pytest >/dev/null 2>&1); rc=$?; rm -f "$T/rc"
[ "$rc" = 1 ] && ok "pytest failure exit code passed through" || bad "pytest failure exit code ($rc)"

echo "[schema-v4-check]"
rm -f "$T/calls"; (cd "$WT" && run_w schema-v4-check >"$T/out" 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q 'up to date' "$T/out" && ok "unchanged schema -> exit 0" || bad "unchanged schema ($rc $(cat "$T/out"))"
echo 'openapi: 3.1.0' > "$T/schema"
(cd "$WT" && run_w schema-v4-check >"$T/out" 2>&1); rc=$?
[ "$rc" = 1 ] && grep -q '^+openapi: 3.1.0' "$T/out" && grep -q 'stale' "$T/out" && ok "stale schema -> exit 1 with diff" || bad "stale schema ($rc $(cat "$T/out"))"
git -C "$WT" checkout -q -- docs/api/v4/openapi.yaml; rm -f "$T/schema"
echo 1 > "$T/rc"; rm -f "$T/calls"; (cd "$WT" && run_w schema-v4-check >/dev/null 2>&1); rc=$?; rm -f "$T/rc"
[ "$rc" = 1 ] && [ "$(grep -c spectacular "$T/calls")" = 1 ] && ok "schema-v4 failure stops before the compare" || bad "schema-v4 failure stops ($rc)"

echo "[stack not up]"
rm -f "$T/net_ok"; block "network missing" pytest; grep -q 'never starts postgres' "$T/err" && ok "network missing explains" || bad "network missing explains"; touch "$T/net_ok"
rm -f "$T/pg_ok"; block "postgres not running" manage check; grep -q 'cardholder_local_postgres is not running' "$T/err" && ok "postgres down explains" || bad "postgres down explains"; touch "$T/pg_ok"

echo "[blocked]"
(cd "$WT" && run_w --help >/dev/null 2>"$T/err"); [ $? = 0 ] && grep -q "capture KIND ID" "$T/err" && ok "--help exits 0 with usage" || bad "--help"
block "no command (usage, exit 2)"
block "bare manage" manage
block "manage shell" manage shell
block "manage migrate" manage migrate
block "makemigrations without --check" manage makemigrations
block "makemigrations extra arg" manage makemigrations --check app
block "schema-v4 extra arg" schema-v4 --file /etc/passwd
block "unknown recipe" up
block "docker flag" --entrypoint /bin/sh
block "compose -f via pytest" pytest -f other.yml
block "pytest -p plugin" pytest -p evil
block "pytest --rootdir" pytest --rootdir=/
block "pytest absolute path" pytest /etc/passwd
block "pytest .." pytest ../x
block "pytest -c config" pytest -c /tmp/x.ini
CWD="$OTHER" block "card-core repo" pytest
CWD="$CS" block "company folder" pytest
rm -f "$T/calls"; (cd "$WT" && CLAUDE_COMPANY=acme "$W" pytest >/dev/null 2>"$T/err"); [ $? != 0 ] && [ ! -e "$T/calls" ] && ok "block  wrong company" || bad "block  wrong company"
rm -f "$T/calls"; (cd "$WT" && CLAUDE_COMPANY=cryptospace SANDBOX_RUNTIME=1 "$W" pytest >/dev/null 2>"$T/err"); [ $? != 0 ] && [ ! -e "$T/calls" ] && grep -q 'inside the sandbox' "$T/err" && ok "block  SANDBOX_RUNTIME" || bad "block  SANDBOX_RUNTIME"
mv "$MAIN/.envs/.local/.postgres" "$T/pg.bak"; block "missing .postgres" pytest
grep -q 'outside the session' "$T/err" && ! grep -q Sup3r "$T/err" && ok "missing .postgres explains (no values)" || bad "missing .postgres explains"
mv "$T/pg.bak" "$MAIN/.envs/.local/.postgres"

echo "[capture]"
FD="$WT/docs/ai/features/kyc-single"
echo 1 > "$T/rc"
(cd "$WT" && run_w capture red T003 --feature kyc-single --expect-fail -- pytest cardholder/kyc/tests/test_a.py >"$T/out" 2>"$T/err"); rc=$?; rm -f "$T/rc"
[ "$rc" = 0 ] && ok "capture red (expected fail) exits 0" || bad "capture red exit ($rc $(cat "$T/err"))"
E="$FD/evidence/red/T003.txt"
test -f "$E" && ok "red evidence file written" || bad "red evidence file written"
for k in captured clock_source command exit kind id tree diff_hash sha256 raw branch head; do
  grep -q "^# $k: " "$E" || { bad "header has $k"; continue; }
done; ok "header has the crisol required keys plus branch and head"
grep -q '^# exit: 1$' "$E" && ok "header exit 1" || bad "header exit 1"
grep -q '^# command: core-just pytest cardholder/kyc/tests/test_a.py$' "$E" && ok "header command is the helper command" || bad "header command ($(grep command "$E"))"
grep -q '^# branch: kyc-level-single-rule$' "$E" && ok "header branch" || bad "header branch"
grep -q "^# tree: $(git -C "$WT" rev-parse --short=12 HEAD)$" "$E" && ok "header tree = short HEAD" || bad "header tree"
grep -q '^# raw: docs/ai/features/kyc-single/evidence/raw/red-T003.txt$' "$E" && ok "header raw path" || bad "header raw path"
grep -q '^# runner_summary: ===== 3 passed' "$E" && ok "runner summary" || bad "runner summary"
grep -q '^---$' "$E" && ok "header/body separator" || bad "header/body separator"
! grep -rq 'Sup3rS3cretPw\|dummy-django-secret' "$FD/evidence" && ok "no env values in evidence" || bad "no env values in evidence"
test -f "$FD/evidence/raw/red-T003.txt" && ok "raw output written" || bad "raw output written"
python3 - "$FD/evidence/captures.jsonl" <<'PY' && ok "ledger row" || bad "ledger row"
import json,sys; r=[json.loads(l) for l in open(sys.argv[1])]
assert len(r)==1 and r[0]["kind"]=="red" and r[0]["id"]=="T003" and r[0]["exit"]==1 and r[0]["file"].endswith("evidence/red/T003.txt")
PY
sleep 1
(cd "$WT" && CRISOL_FEATURE=kyc-single run_w capture green T003 --pairs-with T002 --expect-pass -- pytest cardholder/kyc/tests/test_a.py >"$T/out" 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q '^# pairs-with: T002$' "$FD/evidence/green/T003.txt" && ok "capture green via CRISOL_FEATURE" || bad "capture green ($rc $(cat "$T/out"))"
[ "$(wc -l < "$FD/evidence/captures.jsonl")" = 2 ] && ok "ledger appended" || bad "ledger appended"
(cd "$WT" && run_w capture verify full-suite --feature kyc-single -- pytest >"$T/out" 2>&1)
test -f "$FD/evidence/gate/full-suite.txt" && grep -q '^# kind: gate$' "$FD/evidence/gate/full-suite.txt" && ok "verify -> gate evidence" || bad "verify -> gate evidence"
(cd "$WT" && run_w capture suite tests --feature kyc-single -- pytest >"$T/out" 2>&1)
test -f "$FD/evidence/tests.txt" && ok "suite tests -> evidence/tests.txt" || bad "suite tests"
(cd "$WT" && run_w capture gate schema --feature kyc-single -- schema-v4-check >"$T/out" 2>&1)
grep -q '^# command: core-just schema-v4-check$' "$FD/evidence/gate/schema.txt" && ok "capture schema-v4-check" || bad "capture schema-v4-check"
echo 1 > "$T/rc"; (cd "$WT" && run_w capture green T004 --feature kyc-single --expect-pass -- pytest >"$T/out" 2>&1); rc=$?; rm -f "$T/rc"
[ "$rc" = 1 ] && grep -q 'FAIL: expected a passing run' "$T/out" && ok "unmet expectation -> exit 1" || bad "unmet expectation ($rc)"
block "capture without feature" capture red T005 -- pytest
block "capture unknown feature" capture red T005 --feature nope -- pytest
block "capture bad kind" capture probe T005 --feature kyc-single -- pytest
block "capture bad id" capture red ../x --feature kyc-single -- pytest
block "capture suite bad id" capture suite unit --feature kyc-single -- pytest
block "capture disallowed command" capture red T005 --feature kyc-single -- manage shell
block "capture no --" capture red T005 --feature kyc-single pytest
block "capture unknown option" capture red T005 --feature kyc-single --cwd / -- pytest
# symlinked evidence folder must not be followed
mkdir -p "$T/outside"; ln -s "$T/outside" "$FD/evidence/probe-link"
rm -rf "$FD/evidence/red"; ln -s "$T/outside" "$FD/evidence/red"
(cd "$WT" && run_w capture red T006 --feature kyc-single -- pytest >"$T/out" 2>"$T/err"); rc=$?
[ "$rc" != 0 ] && [ -z "$(ls -A "$T/outside")" ] && ok "symlinked evidence/red refused (nothing written outside)" || bad "symlinked evidence/red ($rc)"
rm "$FD/evidence/red"
echo secret > "$T/outside/target"; mkdir -p "$FD/evidence/red"; ln "$T/outside/target" "$FD/evidence/red/T007.txt" 2>/dev/null || ln -s "$T/outside/target" "$FD/evidence/red/T007.txt"
(cd "$WT" && run_w capture red T007 --feature kyc-single -- pytest >/dev/null 2>&1)
[ "$(cat "$T/outside/target")" = secret ] && ok "existing link at the evidence path is replaced, target untouched" || bad "link target overwritten"

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
