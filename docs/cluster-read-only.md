# Create a read-only cluster identity

Follow this guide to create the file `kubeconfig-ro` for a Kubernetes cluster. Every agent of the
environment uses this identity. The example company is `acme`.

The identity is the limit. Recinto does not filter `kubectl` commands, so an agent can do everything
that the identity can do.

## Before you start

You need `kubectl` on the computer, with an admin context for the cluster. Do not copy the admin
kubeconfig into the VM.

## 1. Create the identity

1. Save this text as `recinto-readonly.yaml`:

   ```yaml
   apiVersion: v1
   kind: ServiceAccount
   metadata:
     name: recinto-readonly
     namespace: kube-system
   ---
   apiVersion: rbac.authorization.k8s.io/v1
   kind: ClusterRoleBinding
   metadata:
     name: recinto-readonly-view
   roleRef:
     apiGroup: rbac.authorization.k8s.io
     kind: ClusterRole
     name: view
   subjects:
     - kind: ServiceAccount
       name: recinto-readonly
       namespace: kube-system
   ```

2. Run `kubectl apply -f recinto-readonly.yaml`.

The built-in role `view` reads most objects of a namespace, and
[it does not read Secrets](https://kubernetes.io/docs/reference/access-authn-authz/rbac/#user-facing-roles).
It does read ConfigMaps, the environment values in a pod definition and the logs. Check that no
secret value is in those places.

To limit the identity to some namespaces, replace the `ClusterRoleBinding` with one `RoleBinding` to
`view` in each namespace.

## 2. Build the kubeconfig

Run these commands in one terminal on the computer, with the admin context selected:

```sh
umask 077
DIR=$(mktemp -d)
RO="$DIR/kubeconfig-ro"
SERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
kubectl config view --raw --minify --flatten -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > "$DIR/ca.crt"
TOKEN=$(kubectl -n kube-system create token recinto-readonly --duration=24h)
kubectl --kubeconfig "$RO" config set-cluster acme --server="$SERVER" --certificate-authority="$DIR/ca.crt" --embed-certs
kubectl --kubeconfig "$RO" config set-credentials recinto-readonly --token="$TOKEN"
kubectl --kubeconfig "$RO" config set-context acme-readonly --cluster=acme --user=recinto-readonly
kubectl --kubeconfig "$RO" config use-context acme-readonly
unset TOKEN
```

The cluster can give the token a shorter or a longer life than `--duration` asks for.

## 3. Check the identity

```sh
kubectl --kubeconfig "$RO" auth can-i list pods --all-namespaces
kubectl --kubeconfig "$RO" auth can-i get secrets --all-namespaces
kubectl --kubeconfig "$RO" auth can-i create pods/exec --all-namespaces
kubectl --kubeconfig "$RO" auth can-i delete deployments --all-namespaces
```

The first answer must be `yes`, and the other three must be `no`. With a `RoleBinding`, use
`-n <namespace>` in place of `--all-namespaces`.

## 4. Place the file

1. Copy the file into the VM:

   ```sh
   limactl shell --workdir / acme bash -lc 'umask 077; cat > ~/.config/recinto/credentials/kubeconfig-ro && chmod 600 ~/.config/recinto/credentials/kubeconfig-ro' < "$RO"
   ```

2. Remove the copy on the computer: `rm -r "$DIR"`.
3. After the first placement, run `recinto-bootstrap acme restart`.

When the token expires, do sections 2 to 4 again. No restart is necessary then.
