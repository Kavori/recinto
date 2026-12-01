# Cryptospace read-only cluster identity

Applied 2026-11-24 15:15 Europe/Madrid from Enrique's Mac with the admin context, after his yes
(15:11, via Jarvis). Not managed by Flux. The batch jobs/cronjobs read rule was added at 15:27 (approved).

| Object | Name |
|---|---|
| ServiceAccount | `kube-system/claude-readonly` (no automount) |
| ClusterRole (rule set only) | `claude-readonly`: get/list/watch pods, pods/log, events, services, deployments, replicasets, batch jobs and cronjobs; get/list pod metrics |
| RoleBinding | `claude-readonly` in `cryptospace`, `cryptospace-staging`, `cryptospace-develop` |

No Secrets, no ConfigMaps, no exec/attach/port-forward/proxy, no writes, nothing in other
namespaces, no nodes or namespaces (cluster scope). Verified with `auth can-i` as the SA.

## Kubeconfig

`~/.company-env/cryptospace/kubeconfig-readonly` (600), context `cryptospace-readonly`, bearer
token from `kubectl create token`. EKS caps bound tokens at **24h**, so the token expires a day
after minting. Renew (needs the admin SSO session, never prints the token):

```sh
~/agent-isolation-kubectl-ro/renew-ro-token.sh
```

A long-lived `kubernetes.io/service-account-token` Secret would avoid the daily renewal but is a
standing credential; it is not created.

## Session wiring

`~/agent-isolation-kubectl-ro/patch-kubectl-ro.sh` (KUBE_FILE=kubeconfig-readonly) installed
`~/.claude/company-bin/cryptospace/kubectl-ro` pinned to that file and context, allowed
`Bash(kubectl-ro*)` and the EKS API host in the Cryptospace company settings, and hid the full
`kubeconfig` from the sandbox (`denyRead` plus Read/Edit denies). Plain `kubectl` stays denied.
New Cryptospace sessions pick it up; running ones need a restart.

## Rollback

```sh
bash ~/agent-isolation-kubectl-ro/rollback-sa-20261124-151513.sh           # dry run
APPLY=1 bash ~/agent-isolation-kubectl-ro/rollback-sa-20261124-151513.sh   # kubectl delete -f the manifest,
                                       # rm kubeconfig-readonly, patch-kubectl-ro.sh rollback 20261124-151530
```

## Exec identity (round 18): NOT applied

`exec-serviceaccount.yaml` defines `kube-system/claude-ops-exec` with a Role and RoleBinding in
`cryptospace` only (pods/exec create and get, pods get and list, deployments get). It is used only
by the ops role's `kubectl-exec` wrapper, with `~/.company-env/cryptospace/kubeconfig-exec` (600)
minted by `renew-exec-token.sh` (admin SSO profile cs-prod, 1h tokens by default, never printed).
Creating these objects is a cluster change that needs Enrique's own explicit yes. Until then
`kubectl-exec` fails closed. Details, apply and rollback commands: `docs/legacy/ops-exec.md`.
