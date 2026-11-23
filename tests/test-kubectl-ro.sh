#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok/bad always return 0
# Offline tests for the kubectl-ro wrapper: a stub kubectl records what would reach the cluster.
#   bash test-kubectl-ro.sh [path/to/kubectl-ro.in]
# RUN_WITH=/path/to/bash-3.2 runs the wrapper with that shell (macOS ships bash 3.2).
# Also checks the guard hook (lib/company-guard.py, or GUARD=path) still passes kubectl-ro.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
IN="${1:-$HERE/../lib/kubectl-ro.in}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }

mkdir -p "$T/env/acme" "$T/bin" "$T/home"
printf 'apiVersion: v1\nkind: Config\n' > "$T/env/acme/kubeconfig-readonly"
: > "$T/env/acme/aws-config"
cat > "$T/bin/kubectl" <<S
#!/bin/bash
{ printf 'ARGS'; printf ' [%s]' "\$@"; printf '\n'
  printf 'ENV KUBECONFIG=%s KUBERC=%s AWS_CONFIG_FILE=%s EXTRA=%s\n' "\${KUBECONFIG:-}" "\${KUBERC:-}" "\${AWS_CONFIG_FILE:-}" "\${KUBECTL_EXTRA:-}"
} > "$T/calls"
S
chmod 755 "$T/bin/kubectl"
W="$T/kubectl-ro"
run_w() { if [ -n "${RUN_WITH:-}" ]; then "$RUN_WITH" "$W" "$@"; else "$W" "$@"; fi; }
sed -e "s|__CO__|acme|g" -e "s|__KUBECONFIG__|$T/env/acme/kubeconfig-readonly|g" \
    -e "s|__CONTEXT__|acme-prod|g" -e "s|__KUBECTL__|$T/bin/kubectl|g" -e "s|__AWSDIR__|$T/env/acme|g" "$IN" > "$W"
chmod 755 "$W"
grep -q '__[A-Z]*__' "$W" && bad "placeholders left in wrapper" || ok "all placeholders filled"

allow() {  # allow NAME ARGS...  -> must reach the stub with the pinned flags
  local name="$1"; shift; rm -f "$T/calls"
  if HOME="$T/home" TMPDIR="$T" run_w "$@" >/dev/null 2>"$T/err" && [ -s "$T/calls" ] \
     && grep -q "\[--kubeconfig=$T/env/acme/kubeconfig-readonly\] \[--context=acme-prod\] \[--cache-dir=$T/kubectl-ro-acme-cache\]" "$T/calls"; then
    ok "allow  $name"
  else bad "allow  $name ($(cat "$T/err" 2>/dev/null))"; fi
}
block() {  # block NAME ARGS...  -> exit 2 and the stub never runs
  local name="$1"; shift; rm -f "$T/calls"
  HOME="$T/home" run_w "$@" >/dev/null 2>"$T/err"; local rc=$?
  if [ "$rc" = 2 ] && [ ! -e "$T/calls" ]; then ok "block  $name"; else bad "block  $name (rc=$rc)"; fi
}

echo "[allowed]"
allow "get pods"                      get pods
allow "get pods -n ns -o wide"        get pods -n kube-system -o wide
allow "get pods -A -l app=web"        get pods -A -l app=web
allow "get deploy,svc -oyaml"         get deploy,svc -oyaml
allow "get pods -nkube-system"        get pods -nkube-system
allow "get pods -Aw"                  get pods -Aw
allow "get configmaps -o json"        get configmaps -o json
allow "get jsonpath with glob chars"  get pods -o 'jsonpath={.items[*].metadata.name}'
allow "get secretstores (CRD)"        get secretstores.external-secrets.io -A
allow "get events --sort-by"          get events --sort-by=.lastTimestamp -n default
allow "get --namespace=x"             get pods --namespace=default --show-labels
allow "describe pod"                  describe pod web-1 -n default
allow "describe secret (keys+sizes)"  describe secret db -n default
allow "logs pod --tail -c"            logs web-1 -c app --tail=50 -n default
allow "logs deploy/x -f --since"      logs deploy/web -f --since=10m
allow "logs -p"                       logs web-1 -p
allow "top pod"                       top pod -n default
allow "top nodes"                     top nodes
allow "version --client"              version --client
allow "version"                       version

echo "[blocked]"
for v in exec apply delete edit patch scale rollout port-forward cp attach run create label annotate \
         auth proxy replace set expose autoscale cordon drain taint debug wait certificate plugin \
         cluster-info api-resources explain diff kustomize events alpha completion; do
  block "verb $v" "$v" pods
done
block "no arguments"
block "config view"                   config view
block "config use-context"            config use-context other
block "config current-context extra"  config current-context --kubeconfig=/x
block "get secrets"                   get secrets
block "get secret name"               get secret db -n default
block "get Secret (case)"             get Secret
block "get secrets.v1"                get secrets.v1 -A
block "get secret/name"               get secret/db -o yaml
block "get pods,secrets"              get pods,secrets
block "get all,secret"                get all,secret -A
block "--context override"            get pods --context=other
block "--context two-token"           get pods --context other
block "--kubeconfig"                  get pods --kubeconfig=/tmp/k
block "--server"                      get pods --server=https://evil.example
block "-s short"                      get pods -s https://evil.example
block "-As cluster smuggles -s"       get pods -As https://evil.example
block "--token"                       get pods --token=abc
block "--as"                          get pods --as=system:admin
block "--as-group"                    get pods --as-group=system:masters
block "--user"                        get pods --user=admin
block "--cluster"                     get pods --cluster=other
block "--insecure-skip-tls-verify"    get pods --insecure-skip-tls-verify
block "--raw"                         get --raw /api/v1/namespaces/default/secrets
block "-f file"                       get -f deploy.yaml
block "-k kustomize"                  get -k overlay
block "-v=9 (token in logs)"          get pods -v=9
block "--v=9"                         get pods --v=9
block "--cache-dir"                   get pods --cache-dir=/tmp/x
block "--profile-output"              get pods --profile=cpu --profile-output=/tmp/p
block "--kuberc"                      get pods --kuberc=/tmp/rc
block "double dash"                   get pods -- --context=x
block "logs --insecure-skip-tls-verify-backend" logs web-1 --insecure-skip-tls-verify-backend
block "logs -s"                       logs web-1 -s https://x
block "describe -f"                   describe -f x.yaml
block "top without pod|node"          top --containers
block "version --kubeconfig"          version --kubeconfig=/x
block "help via -o on describe"       describe pods -o yaml
block "flag before verb"              --context=other get pods
block "unknown short flag"            get pods -x

echo "[pinning]"
rm -f "$T/calls"
KUBECONFIG=/etc/other KUBERC=/tmp/rc KUBECTL_EXTRA=1 AWS_CONFIG_FILE=/etc/other-aws HOME="$T/home" \
  run_w get pods >/dev/null 2>&1
grep -q "ENV KUBECONFIG=$T/env/acme/kubeconfig-readonly KUBERC=off AWS_CONFIG_FILE=$T/env/acme/aws-config EXTRA=$" "$T/calls" \
  && ok "env overrides ignored (KUBECONFIG, KUBERC, KUBECTL_*, AWS_CONFIG_FILE)" || bad "env not pinned: $(cat "$T/calls")"
out="$(run_w config current-context 2>/dev/null)"
[ "$out" = acme-prod ] && [ ! -e "$T/calls.x" ] && ok "config current-context prints the pinned context" || bad "current-context: $out"
rm -f "$T/calls"; run_w get pods 'a b' >/dev/null 2>&1
grep -q '\[a b\]' "$T/calls" && ok "arguments passed through unchanged" || bad "argument quoting"

GUARD="${GUARD:-$HERE/../lib/company-guard.py}"
if [ -f "$GUARD" ]; then
  echo "[guard hook]"
  mkdir -p "$T/P/acme/repo"
  printf '{"companies":{"acme":{"roots":["%s"],"settings":"%s"}}}' "$T/P/acme" "$T/P/acme/.claude/settings.json" > "$T/map.json"
  g() { jq -nc --arg c "$T/P/acme/repo" --arg cmd "$1" '{cwd:$c,tool_name:"Bash",tool_input:{command:$cmd}}' \
        | COMPANY_ISOLATION_MAP="$T/map.json" COMPANY_ISOLATION_ID=acme HOME="$T" \
          sh -c 'python3 "$0"; exit $?' "$GUARD" --settings "$T/P/acme/.claude/settings.json" \
        | jq -rs '.[0].hookSpecificOutput.permissionDecision // "pass"'; }
  [ "$(g 'kubectl-ro get pods -n default')" = pass ] && ok "guard passes kubectl-ro in a wrapped session" || bad "guard blocked kubectl-ro"
  mkdir -p "$T/P/other"; printf '{"companies":{"acme":{"roots":["%s"],"settings":"%s"},"other":{"roots":["%s"],"settings":"/x"}}}' \
    "$T/P/acme" "$T/P/acme/.claude/settings.json" "$T/P/other" > "$T/map.json"
  [ "$(g "kubectl-ro get pods -o go-template-file=$T/P/other/t.tmpl")" = deny ] && ok "guard still blocks other-company paths in kubectl-ro args" || bad "guard let another company's path through"
fi

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
