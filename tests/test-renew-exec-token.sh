#!/usr/bin/env bash
# shellcheck disable=SC2015  # A && B || C on purpose
# Offline test of ops/cryptospace/renew-exec-token.sh with fake kubectl and aws in a throwaway HOME.
# Usage: tests/test-renew-exec-token.sh
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"; RS="$R/ops/cryptospace/renew-exec-token.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }
chk() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }
export HOME="$T/home"; mkdir -p "$HOME/.company-env/cryptospace" "$T/bin"
unset CLAUDE_COMPANY CLAUDE_OPS_ROLE CLAUDECODE || true
printf 'admin\n' > "$HOME/.company-env/cryptospace/kubeconfig"
OUT="$HOME/.company-env/cryptospace/kubeconfig-exec"
SECRET="tok-SECRET-123"
cat > "$T/bin/aws" <<'F'
#!/bin/bash
[ -f "$FAKE_DIR/sso-expired" ] && exit 255
[ "$AWS_PROFILE" = cs-prod ] || exit 254
echo 123456789012
F
cat > "$T/bin/kubectl" <<F
#!/bin/bash
D="$T"
echo "\$*" >> "\$D/kubectl.log"
case "\$*" in
  *"get serviceaccount claude-ops-exec -n kube-system"*) [ -f "\$D/no-sa" ] && exit 1; echo serviceaccount/claude-ops-exec ;;
  *"get rolebinding claude-ops-exec -n cryptospace"*) echo rolebinding/claude-ops-exec ;;
  *"config view --minify --raw"*) echo Q0EtREFUQQ== ;;
  *"config view --minify"*) echo https://k8s.example:443 ;;
  *"create token claude-ops-exec -n kube-system --duration="*) echo "$SECRET" ;;
  *"auth can-i create pods --subresource=exec -n cryptospace") echo yes ;;
  *"auth can-i create pods/exec"*) echo no; exit 1 ;;
  *"auth can-i get secrets -n cryptospace") if [ -f "\$D/leaky" ]; then echo yes; else echo no; exit 1; fi ;;
  *"auth can-i"*) echo no; exit 1 ;;
  *) echo "unexpected: \$*" >&2; exit 3 ;;
esac
F
chmod 755 "$T/bin/aws" "$T/bin/kubectl"
export PATH="$T/bin:$PATH" FAKE_DIR="$T"
run() { "$RS" "$@" > "$T/o" 2>&1; }
chk "shellcheck" shellcheck "$RS"
chk "dry run: ok, writes nothing" sh -c "'$RS' > '$T/o' 2>&1 && grep -q 'dry run: SSO session ok' '$T/o' && test ! -e '$OUT'"
chk "dry run: no token minted" sh -c "! grep -q 'create token' '$T/kubectl.log'"
chk "inside a Claude session: refused" sh -c "! CLAUDE_OPS_ROLE=cryptospace APPLY=1 '$RS' >/dev/null 2>&1 && ! CLAUDECODE=1 APPLY=1 '$RS' >/dev/null 2>&1 && test ! -e '$OUT'"
for d in 5m 25h 1d abc 0h 90s; do chk "DURATION=$d refused" sh -c "! DURATION=$d APPLY=1 '$RS' >/dev/null 2>&1 && test ! -e '$OUT'"; done
touch "$T/sso-expired"
chk "expired SSO: refused with the login hint" sh -c "! APPLY=1 '$RS' > '$T/o' 2>&1; grep -q 'aws sso login --profile cs-prod' '$T/o' && test ! -e '$OUT'"
rm -f "$T/sso-expired"; touch "$T/no-sa"
chk "no ServiceAccount: refused, says it needs Enrique's yes" sh -c "! APPLY=1 '$RS' > '$T/o' 2>&1; grep -q \"needs Enrique's yes\" '$T/o' && test ! -e '$OUT'"
rm -f "$T/no-sa"; touch "$T/leaky"
chk "unexpected permissions (secrets readable): nothing written" sh -c "! APPLY=1 '$RS' > '$T/o' 2>&1; grep -q 'unexpected permissions' '$T/o' && test ! -e '$OUT' && ! ls -a '$HOME/.company-env/cryptospace' | grep -q '^\.kubeconfig-exec'"
rm -f "$T/leaky"
APPLY=1 DURATION=30m "$RS" > "$T/o" 2>&1; rc=$?
chk "apply: exit 0" test "$rc" = 0
chk "apply: kubeconfig 600 with token, context, namespace" sh -c "test \"\$(stat -c %a '$OUT')\" = 600 && grep -q 'token: $SECRET' '$OUT' && grep -qx 'current-context: cryptospace-exec' '$OUT' && grep -qx '    namespace: cryptospace' '$OUT'"
chk "apply: token never printed" sh -c "! grep -q SECRET '$T/o'"
chk "apply: token not on any command line" sh -c "! grep -q SECRET '$T/kubectl.log'"
chk "apply: exec checked with --subresource, never as pods/exec" sh -c "grep -q 'auth can-i create pods --subresource=exec -n cryptospace\$' '$T/kubectl.log' && ! grep -q 'can-i [a-z]* pods/' '$T/kubectl.log'"
chk "apply: 30m token requested" grep -q 'create token claude-ops-exec -n kube-system --duration=30m' "$T/kubectl.log"
now=$(date +%s); e=$(cat "$OUT.expires")
chk "apply: expiry recorded about 30 minutes ahead" sh -c "test $e -gt $(( now + 1500 )) && test $e -le $(( now + 1800 ))"
chk "--revoke-local removes the exec kubeconfig" sh -c "'$RS' --revoke-local >/dev/null && test ! -e '$OUT' && test ! -e '$OUT.expires'"
echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
