#!/usr/bin/env bash
# shellcheck disable=SC2015  # A && B || C on purpose
# Unit tests for lib/kubectl-exec.in (round 18, ops role exec wrapper) with a fake kubectl.
# Touches nothing outside a temp folder. Usage: tests/test-kubectl-exec.sh
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }
chk() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }

mkdir -p "$T/env" "$T/bin"
K="$T/env/kubeconfig-exec"; A="$T/audit/cryptospace-exec.log"
# the wrapper runs kubectl under env -i, so the fake's output path is baked in
cat > "$T/bin/kubectl" <<F
#!/bin/bash
O="$T/out"
printf 'ARG %s\\n' "\$@" > "\$O"
env | grep -E '^(KUBECONFIG|KUBERC|AWS_[A-Z_]*|GH_TOKEN)=' | sort | sed 's/^/ENV /' >> "\$O"
sed 's/^/STDIN /' >> "\$O"
F
chmod 755 "$T/bin/kubectl"
X="$T/kubectl-exec"
sed -e "s#__CO__#cryptospace#g" -e "s#__NAMESPACE__#cryptospace#g" -e "s#__KUBECONFIG__#$K#g" -e "s#__CONTEXT__#cryptospace-exec#g" \
    -e "s#__KUBECTL__#$T/bin/kubectl#g" -e "s#__AUDIT__#$A#g" -e "s#__RENEW__#renew-exec-token.sh#g" "$R/lib/kubectl-exec.in" > "$X"
chmod 555 "$X"
chk "template: no placeholder left" sh -c "! grep -q '__[A-Z]*__' '$X'"
chk "bash -n" bash -n "$X"
command -v shellcheck >/dev/null && chk "shellcheck" shellcheck "$R/lib/kubectl-exec.in"
export FAKE_OUT="$T/out"
run() { rm -f "$FAKE_OUT"; "$X" "$@" </dev/null 2>"$T/err"; }

echo "[fail closed without a usable exec identity]"
chk "no kubeconfig: refused, says exec is off and needs Enrique's yes" sh -c "! '$X' -n cryptospace deploy/core-api -- id 2>'$T/e1' && grep -q 'exec is off: no exec kubeconfig' '$T/e1' && grep -q \"Enrique's explicit yes\" '$T/e1' && test ! -e '$FAKE_OUT'"
chk "--status without kubeconfig: exec is off" sh -c "'$X' --status | grep -q 'no exec kubeconfig: exec is off'"
printf 'apiVersion: v1\nkind: Config\n' > "$K"; chmod 600 "$K"
chk "kubeconfig without expiry file: refused" sh -c "! '$X' -n cryptospace deploy/core-api -- id 2>'$T/e2' && grep -q 'no expiry recorded' '$T/e2'"
echo "garbage" > "$K.expires"
chk "non-numeric expiry: refused" sh -c "! '$X' -n cryptospace deploy/core-api -- id 2>/dev/null"
echo $(( $(date +%s) - 60 )) > "$K.expires"
chk "expired token: refused" sh -c "! '$X' -n cryptospace deploy/core-api -- id 2>'$T/e3' && grep -q 'expired' '$T/e3'"
chk "--status with expired token" sh -c "'$X' --status | grep -q 'token expired'"
echo $(( $(date +%s) + 3600 )) > "$K.expires"
chk "--status with valid token: minutes left, no kubeconfig contents" sh -c "'$X' --status > '$T/st' && grep -q 'token valid for' '$T/st' && ! grep -q 'apiVersion' '$T/st'"

echo "[the allowed shape runs kubectl with the pinned identity]"
rm -f "$FAKE_OUT"
GH_TOKEN=s3cret AWS_PROFILE=admin KUBECONFIG=/tmp/admin "$X" -n cryptospace -c base-chart -i deploy/core-api -- python manage.py shell <<'PY' 2>"$T/err"
print("hello")
PY
chk "argv: pinned kubeconfig, context, cache, exec -n -i -c target -- command" sh -c "test \"\$(grep '^ARG' '$FAKE_OUT' | tr '\n' ' ')\" = 'ARG --kubeconfig=$K ARG --context=cryptospace-exec ARG --cache-dir=${TMPDIR:-/tmp}/kubectl-exec-cryptospace-cache ARG exec ARG -n ARG cryptospace ARG -i ARG -c ARG base-chart ARG deploy/core-api ARG -- ARG python ARG manage.py ARG shell '"
chk "env: KUBECONFIG pinned, KUBERC off, no AWS or tokens" sh -c "grep -qx 'ENV KUBECONFIG=$K' '$FAKE_OUT' && grep -qx 'ENV KUBERC=off' '$FAKE_OUT' && ! grep -q 'AWS_\|GH_TOKEN\|/tmp/admin' '$FAKE_OUT'"
chk "stdin (heredoc) reaches the command" grep -qx 'STDIN print("hello")' "$FAKE_OUT"
chk "audit line: target, container, stdin flag, command; no stdin contents" sh -c "grep -q 'target=deploy/core-api	container=base-chart	stdin=1	cmd=python manage.py shell' '$A' && ! grep -q hello '$A'"
run --namespace=cryptospace pod/core-api-7d9c5-abcde -- ls /app
chk "--namespace= form and pod target" sh -c "grep -qx 'ARG pod/core-api-7d9c5-abcde' '$FAKE_OUT' && ! grep -qx 'ARG -i' '$FAKE_OUT'"
run --namespace cryptospace core-api-1 -- id
chk "bare pod name" grep -qx 'ARG core-api-1' "$FAKE_OUT"
run -n cryptospace deploy/core-api -- sh -c 'echo "a; b" | wc -c'
chk "command words passed through unchanged (no local shell)" grep -qx 'ARG echo "a; b" | wc -c' "$FAKE_OUT"

echo "[everything else is refused before kubectl runs]"
for a in "deploy/core-api -- id" "-n default deploy/x -- id" "-n cryptospace-staging deploy/x -- id" "-n kube-system deploy/x -- id" \
         "-n cryptospace -n cryptospace deploy/x -- id" "--namespace=cryptospace -n default deploy/x -- id" "-ncryptospace deploy/x -- id" \
         "-n cryptospace --context admin deploy/x -- id" "-n cryptospace --context=admin deploy/x -- id" "-n cryptospace --kubeconfig /tmp/k deploy/x -- id" \
         "-n cryptospace --token t deploy/x -- id" "-n cryptospace --as admin deploy/x -- id" "-n cryptospace -s https://x deploy/x -- id" \
         "-n cryptospace --server=https://x deploy/x -- id" "-n cryptospace --raw /x deploy/x -- id" "-n cryptospace -v 9 deploy/x -- id" \
         "-n cryptospace -t deploy/x -- sh" "-n cryptospace -it deploy/x -- sh" "-n cryptospace --tty deploy/x -- sh" "-n cryptospace --stdin=true deploy/x -- sh" \
         "-n cryptospace deploy/x id" "-n cryptospace deploy/x --" "-n cryptospace -- id" "-n cryptospace deploy/x pod/y -- id" \
         "-n cryptospace svc/x -- id" "-n cryptospace deploy/../x -- id" "-n cryptospace deploy/X -- id" "-n cryptospace -c Bad_Name deploy/x -- id" \
         "-n cryptospace -c a -c b deploy/x -- id" "-n" "-c" "" "--status extra"; do
  # shellcheck disable=SC2086
  chk "refused: kubectl-exec $a" sh -c "rm -f '$FAKE_OUT'; ! '$X' $a </dev/null 2>/dev/null && test ! -e '$FAKE_OUT'"
done
echo "$(( $(date +%s) - 1 ))" > "$K.expires"
chk "token expired between calls: refused" sh -c "rm -f '$FAKE_OUT'; ! '$X' -n cryptospace deploy/x -- id 2>/dev/null && test ! -e '$FAKE_OUT'"
echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
