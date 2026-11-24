#!/usr/bin/env bash
# shellcheck disable=SC2015  # A && B || C on purpose
# Unit tests for lib/ops-guard.py (the ops role's PreToolUse hook). Usage: tests/test-ops-guard.sh
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"; G="$R/lib/ops-guard.py"
pass=0; fail=0
run() { jq -n --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}' | python3 "$G" cryptospace; }
allow() { local o; o="$(run "$1")"; if [ -z "$o" ]; then printf '  PASS  allowed: %s\n' "$1"; pass=$((pass+1)); else printf '  FAIL  allowed: %s -> %s\n' "$1" "$o"; fail=$((fail+1)); fi; }
deny()  { local o; o="$(run "$1")"; if jq -e '.hookSpecificOutput.permissionDecision=="deny"' <<<"$o" >/dev/null 2>&1; then printf '  PASS  denied:  %s\n' "$1"; pass=$((pass+1)); else printf '  FAIL  denied:  %s -> %s\n' "$1" "$o"; fail=$((fail+1)); fi; }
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
echo "[non-Bash tools and bad input]"
o="$(jq -n '{tool_name:"Read",tool_input:{file_path:"/x"}}' | python3 "$G" cryptospace)"
[ -z "$o" ] && { echo "  PASS  non-Bash tool passes"; pass=$((pass+1)); } || { echo "  FAIL  non-Bash tool"; fail=$((fail+1)); }
o="$(echo 'not json' | python3 "$G" cryptospace)"
jq -e '.hookSpecificOutput.permissionDecision=="deny"' <<<"$o" >/dev/null && { echo "  PASS  unreadable input is denied"; pass=$((pass+1)); } || { echo "  FAIL  unreadable input"; fail=$((fail+1)); }
echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
