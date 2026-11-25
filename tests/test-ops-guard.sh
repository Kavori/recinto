#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2088  # A && B || C on purpose; literal ~ in refused commands
# Unit tests for lib/ops-guard.py (the ops role's PreToolUse hook). Usage: tests/test-ops-guard.sh
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"; G="$R/lib/ops-guard.py"
pass=0; fail=0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
W="/Users/e/.claude/company-bin/cryptospace/ops/kubectl-exec"
jq -n --arg w "$W" '{company:"cryptospace",namespace:"cryptospace",wrapper:$w}' > "$T/exec.json"
GARGS=(cryptospace)   # the guard's arguments for the current pass
run() { jq -n --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}' | python3 "$G" "${GARGS[@]}"; }
allow() { local o; o="$(run "$1")"; if [ -z "$o" ]; then printf '  PASS  allowed: %s\n' "$1"; pass=$((pass+1)); else printf '  FAIL  allowed: %s -> %s\n' "$1" "$o"; fail=$((fail+1)); fi; }
deny()  { local o; o="$(run "$1")"; if jq -e '.hookSpecificOutput.permissionDecision=="deny"' <<<"$o" >/dev/null 2>&1; then printf '  PASS  denied:  %s\n' "$1"; pass=$((pass+1)); else printf '  FAIL  denied:  %s -> %s\n' "$1" "$o"; fail=$((fail+1)); fi; }
asks()  { local o; o="$(run "$1")"; if jq -e '.hookSpecificOutput.permissionDecision=="ask"' <<<"$o" >/dev/null 2>&1; then printf '  PASS  ask:     %s\n' "${1%%$'\n'*}"; pass=$((pass+1)); else printf '  FAIL  ask:     %s -> %s\n' "$1" "$o"; fail=$((fail+1)); fi; }
corpus() {
echo "[read-only investigation passes]"
for c in "kubectl get pods -n cryptospace" "kubectl -n cryptospace get deploy card-core -o yaml" "kubectl describe pod card-core-1 -n cryptospace" \
         "kubectl logs deploy/card-core -n cryptospace --tail 200 --since 1h" "kubectl top pods -n cryptospace" "kubectl get events -n cryptospace --sort-by .lastTimestamp" \
         "kubectl version --client" "kubectl config current-context" "kubectl-ro get pods -n cryptospace" "kubectl get pods -n cryptospace | grep card-core" \
         "aws eks describe-cluster --name cryptospace" "aws logs filter-log-events --log-group-name /aws/eks/cryptospace/cluster" "aws logs tail /aws/x --since 1h" \
         "aws s3 ls" "aws ec2 describe-instances --region us-east-1 --output json" "aws sts get-caller-identity" \
         "git status" "git log --oneline -5" "git fetch origin" "gh pr view 3" "glab mr view 5" "ls -la" "echo done" "rg card-core docs" \
         "timeout 30 kubectl get pods -n cryptospace" "env FOO=1 kubectl get pods" "bash -c 'kubectl get pods -n cryptospace'"; do allow "$c"; done
echo "[kubectl writes, exec and overrides are refused]"
for c in "kubectl delete pod x -n cryptospace" "kubectl -n cryptospace delete pod x" "kubectl apply -f x.yaml" "kubectl edit deploy card-core" \
         "kubectl exec -it card-core-1 -- sh" "kubectl scale deploy card-core --replicas 0" "kubectl patch deploy x -p '{}'" "kubectl rollout restart deploy/x" \
         "kubectl port-forward svc/x 8080" "kubectl cp x:/a b" "kubectl attach x" "kubectl run t --image busybox" "kubectl create token x" "kubectl label pod x a=b" \
         "kubectl proxy" "kubectl debug x" "kubectl auth can-i --list" "kubectl config use-context other" "kubectl config view --raw" "kubectl config view" \
         "kubectl get secret x -n cryptospace" "kubectl get secrets" "kubectl get Secrets" "kubectl get secrets.v1" "kubectl get pods,secrets" "kubectl get secret/x" \
         "kubectl describe secret x" "kubectl --kubeconfig ~/k get pods" "kubectl --context=admin get pods" "kubectl get pods --token abc" "kubectl get pods --as admin" \
         "kubectl get pods -s https://x" "kubectl get --raw /api"; do deny "$c"; done
echo "[aws writes and secret reads are refused]"
for c in "aws secretsmanager get-secret-value --secret-id x" "aws ssm get-parameter --name x --with-decryption" "aws ssm get-parameters-by-path --path /" \
         "aws sts assume-role --role-arn x" "aws sts get-session-token" "aws eks get-token --cluster-name x" "aws ecr get-login-password" "aws kms decrypt --ciphertext-blob x" \
         "aws ec2 terminate-instances --instance-ids i-1" "aws eks update-cluster-config --name x" "aws s3 cp s3://a/b ." "aws s3 rm s3://a/b" "aws s3api put-object --bucket a" \
         "aws iam create-access-key" "aws configure list" "aws sso login" "aws ec2 describe-instances --profile admin" "aws s3 ls --endpoint-url http://x" \
         "aws rds generate-db-auth-token --hostname x" "aws lambda invoke --function-name x out"; do deny "$c"; done
echo "[merges and pushes are refused]"
for c in "git push origin main" "git push" "git -C repo push" "git merge main" "gh pr merge 3" "glab mr merge 5" "cd x && git push"; do deny "$c"; done
echo "[credential folders are refused]"
for c in "cat ~/.company-env/cryptospace/kubeconfig" "ls ~/.aws" "cat \$HOME/.kube/config" "cp /Users/e/.company-env/x/aws-credentials /tmp" "grep token ~/.aws/sso/cache/x.json"; do deny "$c"; done
echo "[wrapped or hidden forms are refused]"
for c in "sh -c 'kubectl delete pod x'" "bash -lc \"kubectl exec x -- sh\"" "eval kubectl delete pod x" "env kubectl delete pod x" "command kubectl apply -f x" \
         "timeout 10 kubectl exec x -- id" "nohup kubectl delete pod x &" "xargs kubectl delete pod < list" "watch kubectl delete pod x" "/opt/homebrew/bin/kubectl delete pod x" \
         "kubectl get pods; kubectl delete pod x" "kubectl get pods && aws s3 rm s3://a/b" "kubectl get pods | xargs -n1 kubectl delete pod" "echo \$(kubectl delete pod x)" \
         "cat <<E | sh
kubectl delete pod x
E" "sudo kubectl get pods --as admin" "time git push" "true || git merge main"; do deny "$c"; done
}
echo "== pass 1: cryptospace, no exec config (round 15 behaviour)"
GARGS=(cryptospace); corpus
echo "== pass 2: cincel (no exec config: unchanged by round 18)"
GARGS=(cincel); corpus
echo "== pass 3: cryptospace with the exec config (every round 15 decision still holds)"
GARGS=(cryptospace --exec-config "$T/exec.json"); corpus
echo "[round 18: kubectl exec into cryptospace is an ask, through the pinned wrapper only]"
GARGS=(cryptospace --exec-config "$T/exec.json")
HD=$'python manage.py shell <<\'PY\'\nfrom cardholder.apps.feature_flag.models import FeatureFlag\nprint({"key": "wallet_recovery_enabled", "user": f"{1}"})\nPY'
OKX=("$W -n cryptospace deploy/core-api -- python manage.py check"
     "$W --namespace=cryptospace -c base-chart deploy/core-api -- python manage.py shell -c 'print(1)'"
     "$W --namespace cryptospace pod/core-api-7d9c5-abcde -- ls /app"
     "$W -n cryptospace deployment/core-api --container=base-chart -- python manage.py shell -c \"from x import y; print(y)\""
     "$W -c base-chart -n cryptospace -i deploy/core-api -- $HD"
     "$W -n cryptospace -i deploy/core-api -c base-chart -- $HD"$'\n'
     "$W -n cryptospace --stdin deploy/core-api -- $HD"
     "$W --status")
for c in "${OKX[@]}"; do asks "$c"; done
for c in "kubectl -n cryptospace exec deploy/core-api -- python manage.py shell" "kubectl exec -n cryptospace deploy/core-api -- id" \
         "kubectl --namespace=cryptospace exec deploy/core-api -- id" "kubectl exec deploy/core-api -- id" \
         "kubectl --context cryptospace -n cryptospace exec -i deploy/core-api -c base-chart -- python manage.py shell" \
         "kubectl -v 9 exec x -- id" "kubectl -v get exec x -- sh" "kubectl --log-file get exec x -- sh" "kubectl --request-timeout 5s exec x -- id" \
         "$W -n cryptospace-staging deploy/core-api -- id" "$W -n kube-system pod/x -- id" "$W -n default deploy/x -- id" "$W deploy/core-api -- id" \
         "$W -n cryptospace -n default deploy/x -- id" "$W --namespace=default deploy/x -- id" "$W -ncryptospace deploy/x -- id" "$W -n cryptospace deploy/x -n default -- id" \
         "$W -n cryptospace --context admin deploy/x -- id" "$W -n cryptospace --context=admin deploy/x -- id" "$W -n cryptospace --kubeconfig /tmp/k deploy/x -- id" \
         "$W -n cryptospace --token x deploy/x -- id" "$W -n cryptospace --as admin deploy/x -- id" "$W -n cryptospace -s https://x deploy/x -- id" \
         "$W -n cryptospace --server=https://x deploy/x -- id" "$W -n cryptospace -it deploy/x -- sh" "$W -n cryptospace -t deploy/x -- sh" "$W -n cryptospace --tty deploy/x -- sh" \
         "$W -n cryptospace deploy/x id" "$W -n cryptospace deploy/x --" "$W -n cryptospace deploy/x pod/y -- id" "$W -n cryptospace svc/x -- id" \
         "$W -n cryptospace deploy/../x -- id" "$W -n cryptospace deploy/X_Y -- id" "$W -n cryptospace -c 'a b' deploy/x -- id" "$W -n cryptospace" "$W" \
         "$W -n cryptospace deploy/x -- id; rm -rf ~" "$W -n cryptospace deploy/x -- id && kubectl delete pod x" "$W -n cryptospace deploy/x -- id || true" \
         "$W -n cryptospace deploy/x -- id | tee out" "echo hi | $W -n cryptospace -i deploy/x -- cat" "kubectl get pods && $W -n cryptospace deploy/x -- id" \
         "$W -n cryptospace deploy/x -- id &" "( $W -n cryptospace deploy/x -- id )" "{ $W -n cryptospace deploy/x -- id; }" \
         "$W -n cryptospace deploy/x -- id"$'\n'"kubectl delete pod x" "$W -n cryptospace deploy/x -- id"$'\r' \
         "$W -n cryptospace -i deploy/x -- python manage.py shell < /tmp/script.py" "$W -n cryptospace -i deploy/x -- cat < ~/.company-env/cryptospace/kubeconfig" \
         "$W -n cryptospace deploy/x -- id > out.txt" "$W -n cryptospace deploy/x -- id 2>&1" "$W -n cryptospace deploy/x -- echo \$(cat ~/.aws/credentials)" \
         "$W -n cryptospace deploy/x -- echo \"\$(id)\"" "$W -n cryptospace deploy/x -- echo \"\$HOME\"" "$W -n cryptospace deploy/x -- echo \`id\`" \
         "$W -n cryptospace deploy/x -- echo \$HOME" "$W -n cryptospace deploy/x -- ls ~" "$W -n cryptospace deploy/x -- ls *" "$W -n cryptospace deploy/x -- echo {a,b}" \
         "$W -n cryptospace deploy/x -- id # comment" "$W -n cryptospace deploy/x -- echo 'unterminated" \
         "$W -n cryptospace -i deploy/x -- python manage.py shell <<PY"$'\nprint(1)\nPY' \
         "$W -n cryptospace -i deploy/x -- python manage.py shell <<-'PY'"$'\nprint(1)\nPY' \
         "$W -n cryptospace -i deploy/x -- python manage.py shell <<'PY'"$'\nprint(1)\nPY\nkubectl delete pod x' \
         "$W -n cryptospace -i deploy/x -- python manage.py shell <<'PY'"$'\nPY\nrm -rf x\nPY' \
         "$W -n cryptospace -i deploy/x -- python manage.py shell <<'PY'"$'\nprint(1)' \
         "$W -n cryptospace -i deploy/x -- python manage.py shell <<'PY'" \
         "$W -n cryptospace deploy/x -- python manage.py shell <<'PY'"$'\nprint(1)\nPY' \
         "$W -n cryptospace -i deploy/x -- cat <<'A' <<'B'"$'\nx\nA\ny\nB' \
         "env $W -n cryptospace deploy/x -- id" "KUBECONFIG=/tmp/k $W -n cryptospace deploy/x -- id" "timeout 60 $W -n cryptospace deploy/x -- id" \
         "sh -c '$W -n cryptospace deploy/x -- id'" "bash -c \"$W -n cryptospace deploy/x -- id\"" "eval $W -n cryptospace deploy/x -- id" \
         "nohup $W -n cryptospace deploy/x -- id" "exec $W -n cryptospace deploy/x -- id" "command $W -n cryptospace deploy/x -- id" \
         "kubectl-exec -n cryptospace deploy/x -- id" "~/.claude/company-bin/cryptospace/ops/kubectl-exec -n cryptospace deploy/x -- id" \
         "./kubectl-exec -n cryptospace deploy/x -- id" "/tmp/kubectl-exec -n cryptospace deploy/x -- id" "$W.old -n cryptospace deploy/x -- id" \
         "/Users/e/.claude/company-bin/cryptospace/ops/kubectl-exe? -n cryptospace deploy/x -- id" \
         "/Users/e/.claude/company-bin/cryptospace/ops/kubectl-\"exec\" -n cryptospace deploy/x -- id" \
         "/Users/e/.claude/company-bin/cryptospace/ops/kubectl-e* -n cryptospace deploy/x -- id" \
         "cat $W" "cp /tmp/x $W" "ls ~/.company-env/cryptospace/kubeconfig-exec" "cat ~/.company-env/cryptospace/kubeconfig-exec"; do deny "$c"; done
echo "[round 18: without the exec config (cryptospace before the round, cincel always) every exec form is refused]"
for g in "cryptospace" "cincel" "cincel --exec-config $T/exec.json" "cryptospace --exec-config $T/missing.json"; do
  read -ra GARGS <<<"$g"
  echo "  guard args: $g"
  for c in "${OKX[@]}" "kubectl -n cryptospace exec deploy/core-api -- id" "kubectl exec -n cincel deploy/api -- id"; do deny "$c"; done
done
jq -n '{company:"cryptospace",namespace:"kube-system",wrapper:"/Users/e/.claude/company-bin/cryptospace/ops/kubectl-exec"}' > "$T/bad1.json"
jq -n '{company:"cryptospace",namespace:"cryptospace",wrapper:"kubectl-exec"}' > "$T/bad2.json"
jq -n '{company:"cryptospace",namespace:"cryptospace",wrapper:"/usr/bin/kubectl"}' > "$T/bad3.json"
echo 'not json' > "$T/bad4.json"
for b in bad1 bad2 bad3 bad4; do
  GARGS=(cryptospace --exec-config "$T/$b.json")
  echo "  invalid exec config $b: exec stays refused"
  deny "$W -n cryptospace deploy/core-api -- python manage.py check"; deny "kubectl-exec -n kube-system deploy/x -- id"
done
GARGS=(cryptospace --exec-config "$T/exec.json")
o="$(run "$W -n cryptospace -c base-chart -i deploy/core-api -- $HD")"
jq -e '.hookSpecificOutput.permissionDecisionReason|test("target deploy/core-api, container base-chart, stdin on, command: python manage.py shell; stdin is the heredoc below \\(2 line")' <<<"$o" >/dev/null \
  && { echo "  PASS  ask reason names target, container, stdin and command"; pass=$((pass+1)); } || { echo "  FAIL  ask reason: $o"; fail=$((fail+1)); }
echo "[non-Bash tools and bad input]"
GARGS=(cryptospace)
o="$(jq -n '{tool_name:"Read",tool_input:{file_path:"/x"}}' | python3 "$G" cryptospace)"
[ -z "$o" ] && { echo "  PASS  non-Bash tool passes"; pass=$((pass+1)); } || { echo "  FAIL  non-Bash tool"; fail=$((fail+1)); }
o="$(echo 'not json' | python3 "$G" cryptospace)"
jq -e '.hookSpecificOutput.permissionDecision=="deny"' <<<"$o" >/dev/null && { echo "  PASS  unreadable input is denied"; pass=$((pass+1)); } || { echo "  FAIL  unreadable input"; fail=$((fail+1)); }
echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
