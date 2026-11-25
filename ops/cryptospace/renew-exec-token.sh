#!/usr/bin/env bash
# renew-exec-token.sh: short-lived token for the Cryptospace ops exec identity (round 18).
#
# Mints a bound token for kube-system/claude-ops-exec with the admin SSO session (profile cs-prod,
# the same way renew-ro-token.sh renews the read-only token) and writes
# ~/.company-env/cryptospace/kubeconfig-exec (600, context cryptospace-exec, namespace cryptospace)
# plus kubeconfig-exec.expires, which kubectl-exec checks before every call. Run it on the Mac in a
# normal terminal, never inside a Claude session. It never prints the token or the kubeconfig.
#
#   renew-exec-token.sh                  dry run: checks the SSO session and the ServiceAccount, writes nothing
#   APPLY=1 renew-exec-token.sh          mint and write (DURATION=1h by default; 10m to 24h)
#   renew-exec-token.sh --revoke-local   delete the local exec kubeconfig now (kubectl-exec fails closed)
#
# It does not create the ServiceAccount, Role or RoleBinding (ops/cryptospace/exec-serviceaccount.yaml,
# applied 2026-11-25 after Enrique's yes). Without them it stops.
# Overrides: ADMIN_KCFG (default ~/.company-env/cryptospace/kubeconfig), ADMIN_CTX (default: its
# current context; on the Mac use cryptospace), AWS_PROFILE_ADMIN (default cs-prod), DURATION.
# AWS_CONFIG_FILE / AWS_SHARED_CREDENTIALS_FILE default to aws-config / aws-credentials in the env dir.
set -euo pipefail
CO=cryptospace
ENV_DIR="$HOME/.company-env/$CO"
ADMIN_KCFG="${ADMIN_KCFG:-$ENV_DIR/kubeconfig}"
ADMIN_CTX="${ADMIN_CTX:-}"
AWS_PROFILE_ADMIN="${AWS_PROFILE_ADMIN:-cs-prod}"
SA=claude-ops-exec; SA_NS=kube-system; NS=cryptospace; CTX=cryptospace-exec
OUT="$ENV_DIR/kubeconfig-exec"
DURATION="${DURATION:-1h}"

die() { printf 'renew-exec-token: %s\n' "$*" >&2; exit 1; }

if [ "${1:-}" = "--revoke-local" ]; then
  rm -f "$OUT" "$OUT.expires"
  echo "removed $OUT (kubectl-exec is off until the next renewal)"
  exit 0
fi
[ $# -eq 0 ] || die "usage: [APPLY=1] renew-exec-token.sh | renew-exec-token.sh --revoke-local"
[ -z "${CLAUDE_COMPANY:-}${CLAUDE_OPS_ROLE:-}${CLAUDECODE:-}" ] || die "run it in a normal terminal, not inside a Claude session"
case "$DURATION" in
  [1-9]m|[1-9][0-9]m|[1-9][0-9][0-9]m|[1-9][0-9][0-9][0-9]m) secs=$(( ${DURATION%m} * 60 )) ;;
  [1-9]h|[1-9][0-9]h) secs=$(( ${DURATION%h} * 3600 )) ;;
  *) die "DURATION must look like 10m, 30m, 1h (got $DURATION)" ;;
esac
if [ "$secs" -lt 600 ] || [ "$secs" -gt 86400 ]; then die "DURATION must be between 10m and 24h (EKS caps bound tokens at 24h)"; fi
command -v kubectl >/dev/null || die "kubectl not found"
command -v aws >/dev/null || die "aws not found"
[ -r "$ADMIN_KCFG" ] || die "admin kubeconfig $ADMIN_KCFG not readable"
# Same AWS files as renew-ro-token.sh / run-sa.sh (the cs-prod profile lives in the company env dir).
if [ -z "${AWS_CONFIG_FILE:-}" ] && [ -r "$ENV_DIR/aws-config" ]; then export AWS_CONFIG_FILE="$ENV_DIR/aws-config"; fi
if [ -z "${AWS_SHARED_CREDENTIALS_FILE:-}" ] && [ -r "$ENV_DIR/aws-credentials" ]; then export AWS_SHARED_CREDENTIALS_FILE="$ENV_DIR/aws-credentials"; fi
export AWS_PROFILE="$AWS_PROFILE_ADMIN"
aws sts get-caller-identity --output text --query Account >/dev/null 2>&1 \
  || die "the admin SSO session for profile $AWS_PROFILE_ADMIN is expired or missing: aws sso login --profile $AWS_PROFILE_ADMIN"
ka() { if [ -n "$ADMIN_CTX" ]; then kubectl --kubeconfig "$ADMIN_KCFG" --context "$ADMIN_CTX" --request-timeout=20s "$@"
       else kubectl --kubeconfig "$ADMIN_KCFG" --request-timeout=20s "$@"; fi; }
ka get serviceaccount "$SA" -n "$SA_NS" -o name >/dev/null 2>&1 \
  || die "ServiceAccount $SA_NS/$SA does not exist. Creating it is a cluster change that needs Enrique's yes (ops/cryptospace/exec-serviceaccount.yaml)."
ka get rolebinding "$SA" -n "$NS" -o name >/dev/null 2>&1 \
  || die "RoleBinding $NS/$SA does not exist (ops/cryptospace/exec-serviceaccount.yaml, needs Enrique's yes)"
server="$(ka config view --minify -o 'jsonpath={.clusters[0].cluster.server}')"
ca="$(ka config view --minify --raw -o 'jsonpath={.clusters[0].cluster.certificate-authority-data}')"
case "$server" in https://*) ;; *) die "admin context has no https API server" ;; esac
[ -n "$ca" ] || die "admin context has no certificate-authority-data"

if [ "${APPLY:-}" != 1 ]; then
  echo "dry run: SSO session ok ($AWS_PROFILE_ADMIN), $SA_NS/$SA and its RoleBinding in $NS exist."
  echo "APPLY=1 would mint a $DURATION token and write $OUT (600, context $CTX, namespace $NS) and $OUT.expires."
  exit 0
fi

token="$(ka create token "$SA" -n "$SA_NS" --duration="$DURATION")"
[ -n "$token" ] || die "kubectl create token returned nothing"
umask 077
mkdir -p "$ENV_DIR"
tmp="$(mktemp "$ENV_DIR/.kubeconfig-exec.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
printf 'apiVersion: v1\nkind: Config\nclusters:\n- name: %s\n  cluster:\n    server: %s\n    certificate-authority-data: %s\nusers:\n- name: %s\n  user:\n    token: %s\ncontexts:\n- name: %s\n  context:\n    cluster: %s\n    user: %s\n    namespace: %s\ncurrent-context: %s\n' \
  "$CTX" "$server" "$ca" "$SA" "$token" "$CTX" "$CTX" "$SA" "$NS" "$CTX" > "$tmp"
unset token
# check what the new identity can do (yes/no only) before it goes live
kx() { kubectl --kubeconfig "$tmp" --context "$CTX" --request-timeout=20s auth can-i "$@" 2>/dev/null || true; }
bad=""
# Subresources need --subresource: "auth can-i create pods/exec" asks about a pod NAMED exec.
[ "$(kx create pods --subresource=exec -n "$NS")" = yes ] || bad="$bad create-pods-exec-in-$NS=no"
for q in "get secrets -n $NS" "list secrets -n $NS" "create pods --subresource=exec -n cryptospace-staging" \
         "create pods --subresource=exec -n cryptospace-develop" "create pods --subresource=exec -n kube-system" \
         "delete pods -n $NS" "create pods -n $NS" "patch deployments.apps -n $NS" "create pods --subresource=attach -n $NS" \
         "create pods --subresource=portforward -n $NS" "update pods --subresource=ephemeralcontainers -n $NS" \
         "get configmaps -n $NS"; do
  # shellcheck disable=SC2086  # q is a list of words on purpose
  [ "$(kx $q)" = no ] || bad="$bad $(echo "$q" | tr ' ' '-')=yes"
done
[ -z "$bad" ] || die "unexpected permissions ($bad); nothing written, exec stays off"
mv -f "$tmp" "$OUT"; trap - EXIT
chmod 600 "$OUT"
exp=$(( $(date +%s) + secs - 120 ))
printf '%s\n' "$exp" > "$OUT.expires"; chmod 600 "$OUT.expires"
echo "wrote $OUT (600); token valid until $(date -r "$exp" 2>/dev/null || date -d "@$exp"). Check: ~/.claude/company-bin/$CO/ops/kubectl-exec --status"
