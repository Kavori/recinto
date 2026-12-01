# Read-only kubectl in a company session (opt-in)

By default every company session denies `kubectl` (and aws, helm, tofu, terraform). This opt-in
lets one company's sessions **read** its cluster through a pinned wrapper, `kubectl-ro`, while
plain `kubectl` stays denied. Other companies are unaffected.

```
kubectl-ro get <type> [name] [-n ns|-A] [-l sel] [-o wide|yaml|json|jsonpath=...] [-w]
kubectl-ro describe <type> [name] [-n ns|-A]
kubectl-ro logs <pod|type/name> [-c ctr] [--tail N] [--since 1h] [-f] [-p]
kubectl-ro top pod|node [-n ns|-A]
kubectl-ro version [--client]
kubectl-ro config current-context
```

## What it does

* `~/.config/company-isolation/<co>/bin/kubectl-ro` is generated from `lib/kubectl-ro.in` with the
  company's kubeconfig path, context and kubectl binary **hard-coded**. Nothing in the environment
  or on the command line can change them: `--context`, `--kubeconfig`, `--server`/`-s`, `--token`,
  `--as`/`--as-group`/`--as-uid`, `--user`, `--cluster`, `--raw`, `-f`/`-k`, `-v`, `--cache-dir`,
  `--profile*`, `--kuberc`, `--insecure-skip-tls-verify` and `--` are refused because only an
  allowlist of flags per verb is accepted. kubectl runs under `env -i` with a short env allowlist
  (`KUBERC=off`; proxy variables kept, because the sandbox filters network through them).
* Verbs: `get`, `describe`, `logs`, `top`, `version`, `config current-context` (answered by the
  wrapper with the pinned context). Everything else is refused: exec, apply, delete, edit, patch,
  scale, rollout, port-forward, cp, attach, run, create, label, annotate, auth, proxy, plugins...
* `get` on Secrets is refused in any spelling (`secret`, `Secrets`, `secrets.v1`, `secret/x`,
  `pods,secrets`). `describe secret` is allowed: it shows key names and sizes, not values.
* The launcher puts `<co>/bin` first on `PATH` only for that company's sessions.
* The company settings get `allow: Bash(kubectl-ro)`, `Bash(kubectl-ro *)`; `Bash(kubectl *)` stays
  denied; the API host(s) go into `sandbox.network.allowedDomains`; the kubeconfig file goes into
  `allowRead`. With a separate read-only kubeconfig, the full `kubeconfig` is added to `denyRead`
  and to the `Read`/`Edit` denies.
* The wrapper runs **inside the sandbox** with no prompt. The guard hook is unchanged and still
  blocks other companies' paths in its arguments.

## Limits: it is a guard rail, the cluster identity is the boundary

Allowing the API host means any sandboxed process in that session can reach the cluster with any
credentials it can read: the real kubectl by full path or through `env`/`sh -c` (permission rules
match command prefixes), `curl`, or a script. The wrapper only keeps the agent on the read-only
path in normal use. So:

1. **Use a read-only identity** (below). With it, the worst case is reading what `view` can read.
2. Using the full kubeconfig is refused unless you set `"accept_full_kubeconfig": true`. Only do
   that if `scripts/kube-readonly-info.sh <co> kubeconfig --probe` shows the identity cannot write.
3. If the company keeps cloud keys in `~/.company-env/<co>/` (e.g. AWS keys that map to cluster
   admin on EKS), they stay readable to the session through the `allowRead` of that folder and can
   mint an admin token offline. Keep cloud keys for ops work out of `~/.company-env/<co>/`, or
   narrow `allowRead` to the files the session needs.
4. `get` still shows ConfigMaps, plain env values in pod specs and CRDs; `logs` shows what apps log.
5. Auth plugins that call out (role assumption, SSO, OIDC) need their hosts in `extra_hosts` and
   files the sandbox may deny. A static bearer token for a service account is simplest.

## 1. Create a read-only identity (in the cluster, once)

The built-in `view` ClusterRole reads most namespaced objects and pod logs but not Secrets, and
cannot exec, port-forward or write. Add node and metrics reads for `top` and `get nodes`:

```yaml
apiVersion: v1
kind: ServiceAccount
metadata: {name: claude-readonly, namespace: kube-system}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: claude-readonly-view}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: view}
subjects: [{kind: ServiceAccount, name: claude-readonly, namespace: kube-system}]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata: {name: claude-readonly-cluster}
rules:
- {apiGroups: [""], resources: [nodes, namespaces], verbs: [get, list, watch]}
- {apiGroups: [metrics.k8s.io], resources: [nodes, pods], verbs: [get, list]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: claude-readonly-cluster}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: claude-readonly-cluster}
subjects: [{kind: ServiceAccount, name: claude-readonly, namespace: kube-system}]
```

To limit it to some namespaces, use RoleBindings to `view` in those namespaces instead of the
first ClusterRoleBinding. Check for CRDs whose aggregated `view` rules expose sensitive data.

## 2. Build `~/.company-env/<co>/kubeconfig-readonly` (terminal, outside Claude)

```bash
co=globex; E=~/.company-env/$co; RO=$E/kubeconfig-readonly; export KUBECONFIG=$E/kubeconfig
SERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
kubectl config view --raw --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > $E/ro-ca.crt
( umask 077
  kubectl config set-cluster ro --server="$SERVER" --certificate-authority=$E/ro-ca.crt --embed-certs --kubeconfig=$RO >/dev/null
  kubectl config set-credentials claude-readonly --token="$(kubectl -n kube-system create token claude-readonly --duration=720h)" --kubeconfig=$RO >/dev/null
  kubectl config set-context $co-readonly --cluster=ro --user=claude-readonly --kubeconfig=$RO >/dev/null
  kubectl config use-context $co-readonly --kubeconfig=$RO >/dev/null )
rm -f $E/ro-ca.crt; chmod 600 $RO; unset KUBECONFIG
```

The API server may cap `--duration`; renew the token by re-running the `set-credentials` line.
On EKS you can instead give a separate IAM principal an access entry with `AmazonEKSViewPolicy`,
but that puts AWS keys back in the session's path.

## 3. Opt in (`companies.json`)

```bash
scripts/kube-readonly-info.sh globex --probe     # prints the block below from the kubeconfig
```

```json
"kubectl_readonly": {
  "kubeconfig": "kubeconfig-readonly",
  "context": "globex-readonly",
  "api_hosts": ["k8s-api.globex.example"],
  "extra_hosts": [],
  "aws_files": false
}
```

| Key | Meaning |
|---|---|
| `kubeconfig` | file name in `~/.company-env/<co>/` (default `kubeconfig-readonly`) |
| `context` | the context to pin (required) |
| `api_hosts` | API server host name(s), no scheme or port (required) |
| `extra_hosts` | hosts the auth plugin needs, e.g. `sts.<region>.amazonaws.com` |
| `aws_files` | `true` if the auth plugin is `aws`: pins and allows `aws-config`/`aws-credentials` |
| `kubectl` | absolute path of kubectl (default: found on PATH at install time) |
| `accept_full_kubeconfig` | required to use the full `kubeconfig` file (see Limits) |

Then `./install.sh` (plan), `APPLY=1 ./install.sh`, open a new terminal and start `claude` in the
company folder. `scripts/verify.sh` (and `--deep`) include kubectl-ro checks.

## Turning it off

Remove `kubectl_readonly`, run `APPLY=1 ./install.sh`, and delete
`~/.config/company-isolation/<co>/bin` (the installer warns while it exists).
