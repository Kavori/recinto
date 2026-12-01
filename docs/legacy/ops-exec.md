# kubectl exec in the Cryptospace ops role (session-fixes round 18)

Request (Enrique, 2026-11-25 17:00 Madrid, Cryptospace chat, about the ops session's kubectl exec
deny): "Well, it should be allowed to use exec under explicit permission but it should be able to
do that".

Round 18 turns exec into the `cryptospace` namespace, in the Cryptospace ops session only, from a
hard deny into an ask that Enrique approves per exact command. Every other write verb stays denied,
exec into any other namespace stays denied, and CINCEL's ops role is unchanged.

First use: one production flag change for one member (`wallet_recovery_enabled` off, Rocio's
request). Cryptospace has the read, write, verify and rollback commands ready; they need the small
rewrite in "Command shape" below.

## Status

| Piece | State |
|---|---|
| Guard, wrapper, settings, role text (this repository) | in the round 18 PR; install = a session-fixes run, after Enrique's yes |
| Exec ServiceAccount, Role, RoleBinding (`ops/cryptospace/exec-serviceaccount.yaml`) | **NOT applied**. A cluster change: needs Enrique's own explicit yes |
| Exec token and kubeconfig (`ops/cryptospace/renew-exec-token.sh`) | not minted. Needs the ServiceAccount first |

Until the ServiceAccount exists and a token is minted, `kubectl-exec` fails closed with a clear
message and the ops session works as in round 15.

## Command shape

```sh
~/.claude/company-bin/cryptospace/ops/kubectl-exec --status
~/.claude/company-bin/cryptospace/ops/kubectl-exec -n cryptospace [-c CONTAINER] [-i] deploy/NAME -- COMMAND [ARGS...]
```

In the session the first word must be the wrapper's absolute path (as the role file shows it), and
`-n cryptospace` is required. Cryptospace's prepared commands change from

```sh
kubectl --context cryptospace -n cryptospace exec -i deploy/core-api -c base-chart -- python manage.py shell <<'PY'
...
PY
```

to

```sh
/Users/<you>/.claude/company-bin/cryptospace/ops/kubectl-exec -n cryptospace -i deploy/core-api -c base-chart -- python manage.py shell <<'PY'
...
PY
```

(`--context` is dropped: the wrapper pins the exec context.)

What the ops-guard hook accepts as an ask, and nothing else:

* the whole Bash command is one call to the wrapper's exact absolute path (not the bare name, not
  `~/...`, not through `env`, `timeout`, `sh -c`, `eval`, `exec`, `nohup` or `xargs`);
* `-n cryptospace` (or `--namespace cryptospace` / `--namespace=cryptospace`), exactly once; a missing
  namespace is refused, never defaulted;
* optional `-c CONTAINER`, optional `-i` / `--stdin`; no `-t`, no other flag (`--context`,
  `--kubeconfig`, `--token`, `--as`, `-s`/`--server`, `--raw`, ...);
* one target: `deploy/NAME`, `deployment/NAME`, `pod/NAME` or a bare pod name;
* `--` and a command;
* outside quotes only plain word characters: no `;`, `&&`, `||`, `|`, `&`, `(`, `)`, `{`, `}`, `<`,
  `>`, `$`, backticks, globs, `~`, `#` or backslashes. Inside double quotes no `$` or backticks (the
  local shell would expand them);
* at most one quoted heredoc (`<<'PY'` or `<<"PY"`) at the end of the first line, with `-i`. Its first
  terminator line must be the last line; nothing may follow. Unquoted (`<<PY`) and `<<-` heredocs are
  refused because the local shell would expand them.

The hook answers `ask` with a summary (target, container, stdin, command) so the prompt shows what
is being approved. Raw `kubectl exec` in any form (`kubectl -n cryptospace exec ...`,
`kubectl --namespace=cryptospace exec ...`, `kubectl exec ...` in the default namespace) stays
refused, with a hint to use the wrapper. The guard also refuses a flag before the kubectl verb that
could hide it (`kubectl -v get exec ...`, `kubectl --log-file get exec ...`); this tightens round 15
for every company and only refuses more.

## Layers

1. **Identity.** The ops session's `KUBECONFIG` is still the read-only `claude-readonly` token, which
   cannot exec. Exec uses a separate token for `kube-system/claude-ops-exec`, bound by a Role in
   `cryptospace` only: `pods/exec` create and get, `pods` get and list, `deployments` get. No
   Secrets, ConfigMaps, attach, port-forward, ephemeral containers, writes, other namespaces or
   cluster scope.
2. **Credential file.** `~/.company-env/cryptospace/kubeconfig-exec` (600) is closed in the sandbox
   (the env folder `denyRead` stays, the exec file is never re-opened) and has Read/Edit denies in
   both the ops and the normal Cryptospace settings. The normal Cryptospace settings also get
   `denyRead` for the file and Bash denies for the wrapper, so wall sessions never use it.
3. **Wrapper.** `~/.claude/company-bin/cryptospace/ops/kubectl-exec` (555, in the ops folder, which
   is only on `PATH` inside ops-claude and is denyWrite/Edit-denied) pins the exec kubeconfig,
   context `cryptospace-exec`, namespace `cryptospace` and the kubectl binary, runs kubectl under
   `env -i`, re-checks the grammar, refuses without the exec kubeconfig or after the recorded expiry,
   and appends an audit line (time, target, container, stdin flag, command words; never stdin) to
   `~/.claude/ops-audit/cryptospace-exec.log`.
4. **Sandbox exclusion.** `sandbox.excludedCommands` in the ops settings lists only the wrapper's
   exact path (and `path *`), so only that call can read the exec kubeconfig. Any other way to reach
   the wrapper runs in the sandbox and cannot read the file.
5. **Permission.** The ops settings get the ask rule `Bash(<wrapper>*)`; nothing exec-related is in
   `allow`. The ops-guard hook (with `--exec-config <ops>/exec.json`) answers `ask` for the accepted
   shape and `deny` for everything else, so even a broader allow could not auto-approve it.
6. **Role text.** ops.md gets an exec section: show the exact command in the plan, run only the
   approved text, read first and write only after Enrique's yes, stop if exec is off.

## The exec identity (needs Enrique's yes)

Manifest: `ops/cryptospace/exec-serviceaccount.yaml` (ServiceAccount `kube-system/claude-ops-exec`,
Role and RoleBinding `cryptospace/claude-ops-exec`). Applying it is an infrastructure change and
needs Enrique's own explicit yes, separate from merging or installing round 18. When he says yes,
from the Mac with the admin context (profile `cs-prod`):

```sh
kubectl --context <admin> apply --dry-run=server -f ops/cryptospace/exec-serviceaccount.yaml
kubectl --context <admin> apply -f ops/cryptospace/exec-serviceaccount.yaml
kubectl --context <admin> auth can-i create pods --subresource=exec -n cryptospace --as system:serviceaccount:kube-system:claude-ops-exec           # yes
kubectl --context <admin> auth can-i get secrets -n cryptospace --as system:serviceaccount:kube-system:claude-ops-exec                # no
kubectl --context <admin> auth can-i create pods --subresource=exec -n cryptospace-staging --as system:serviceaccount:kube-system:claude-ops-exec   # no
```

Subresources need `--subresource`: `auth can-i create pods/exec` asks about a pod named `exec`
and answers `no` even when exec is allowed.

Rollback: `kubectl --context <admin> delete -f ops/cryptospace/exec-serviceaccount.yaml` (deleting the
RoleBinding stops exec at once; deleting the ServiceAccount invalidates every token minted for it).

## Token renewal (same way as the read-only token)

`ops/cryptospace/renew-exec-token.sh` (copy it next to `~/agent-isolation-kubectl-ro/renew-ro-token.sh`
on the Mac) uses the admin SSO session (profile `cs-prod`) to run `kubectl create token
claude-ops-exec -n kube-system --duration=1h` (10m to 24h with `DURATION`), checks the new
identity with `auth can-i` (exec in `cryptospace` yes; Secrets, ConfigMaps, attach, port-forward,
delete, patch and exec in other namespaces no) and only then writes `kubeconfig-exec` (600) and
`kubeconfig-exec.expires`. Dry run by default, `APPLY=1` to write, `--revoke-local` to delete the
local file at once. It never prints the token and refuses to run inside a Claude session. Short-lived
on purpose: mint it right before an approved exec session, not on a daily schedule.

The read-only token's daily renewal (`renew-ro-token.sh`) is unchanged.

## Install (after Enrique's yes; idle sessions only)

```sh
NO="--no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate"
python3 scripts/session-fixes.py $NO --company cryptospace --company cincel --ops-role --ops-config ops/ops-config.json          # dry run
APPLY=1 python3 scripts/session-fixes.py $NO --company cryptospace --company cincel --ops-role --ops-config ops/ops-config.json  # prints rollback <ts>
```

`ops/ops-config.json` carries the exec pointers (file name, context, namespace; no credentials):

```json
"cryptospace": {"kube": {...}, "exec": {"kubeconfig": "kubeconfig-exec", "context": "cryptospace-exec", "namespace": "cryptospace"}}
```

session-fixes refuses an `exec` block for any company other than Cryptospace, any namespace other
than `cryptospace`, the full or read-only kubeconfig, the read-only context, and extra keys.

Tests: `tests/test-ops-guard.sh` (round 15 corpus in three passes, including CINCEL; exec ask path;
bypass attempts), `tests/test-kubectl-exec.sh`, `tests/test-renew-exec-token.sh`,
`tests/test-session-fixes.sh` ("round 18 ops exec").
