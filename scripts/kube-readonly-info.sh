#!/usr/bin/env bash
# Inspect a company kubeconfig and print the "kubectl_readonly" block for companies.json.
# Run in a normal terminal (outside Claude). Never prints tokens or certificates.
#
#   scripts/kube-readonly-info.sh <company> [kubeconfig-file] [--probe]
#     kubeconfig-file  name inside ~/.company-env/<company>/ (default kubeconfig-readonly)
#     --probe          ask the cluster what the identity may do (read-only `kubectl auth can-i`)
set -euo pipefail
co="${1:?usage: kube-readonly-info.sh <company> [kubeconfig-file] [--probe]}"; shift
file=kubeconfig-readonly; probe=0
for a in "$@"; do case "$a" in --probe) probe=1 ;; *) file="$a" ;; esac; done
command -v kubectl >/dev/null || { echo "kubectl not found"; exit 1; }
KF="$HOME/.company-env/$co/$file"
[ -f "$KF" ] || { echo "no kubeconfig at ~/.company-env/$co/$file (docs/legacy/kubectl-read-only.md)"; exit 1; }
kc() { kubectl --kubeconfig "$KF" "$@"; }
ctxs="$(kc config get-contexts -o name)"
n="$(printf '%s\n' "$ctxs" | grep -c .)"
ctx="$(kc config current-context 2>/dev/null || printf '%s\n' "$ctxs" | head -1)"
echo "kubeconfig: ~/.company-env/$co/$file   contexts: $(printf '%s' "$ctxs" | tr '\n' ' ')"
[ "$n" -gt 1 ] && echo "  several contexts: the block below uses the current one ($ctx); change it if needed"
jp() { kc config view --minify --context "$ctx" -o "jsonpath=$1" 2>/dev/null || true; }
server="$(jp '{.clusters[0].cluster.server}')"
host="$(python3 -c 'import re,sys; m=re.match(r"^https?://(?:[^@/]*@)?([^:/\[\]]+)", sys.argv[1]); print(m.group(1) if m else "")' "$server")"
echo "API server: $server"
xcmd="$(jp '{.users[0].user.exec.command}')"; aws=false
if [ -n "$xcmd" ]; then
  echo "auth: exec plugin '$xcmd' $(jp '{.users[0].user.exec.args}')"
  case "$(basename "$xcmd")" in
    aws|aws-iam-authenticator) aws=true; echo "  needs the company AWS files (aws_files: true); a role ARN also needs sts.<region>.amazonaws.com in extra_hosts" ;;
    *) echo "  unknown plugin: check which hosts and files it needs (extra_hosts)" ;;
  esac
elif [ -n "$(jp '{.users[0].user.token}')" ]; then echo "auth: bearer token (not shown)"
else echo "auth: client certificate or other (check by hand)"; fi
[ -n "$(jp '{.clusters[0].cluster.proxy-url}')" ] && echo "  ! proxy-url is set: the sandbox proxy may be bypassed and fail"
if [ "$probe" = 1 ]; then
  echo "probe (read-only identity means: pods yes, secrets/exec/delete/patch no):"
  for q in "get pods -A" "get secrets -A" "list secrets -A" "create pods/exec -A" "delete pods -A" "patch deployments -A"; do
    # shellcheck disable=SC2086
    printf '  %-22s %s\n' "$q" "$(kc --context "$ctx" --request-timeout=10s auth can-i $q 2>/dev/null | head -1 || echo error)"
  done
fi
echo
echo "companies.json, in the \"$co\" entry:"
cat <<J
  "kubectl_readonly": {
    "kubeconfig": "$file",
    "context": "$ctx",
    "api_hosts": ["$host"],
    "extra_hosts": [],
    "aws_files": $aws$( [ "$file" = kubeconfig ] && printf ',\n    "accept_full_kubeconfig": true' )
  }
J
[ "$file" = kubeconfig ] && echo "WARNING: the full kubeconfig; kubectl-ro is then only a guard rail (docs/legacy/kubectl-read-only.md)"
exit 0
