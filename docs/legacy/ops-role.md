# Ops role (session-fixes round 15)

A separate Claude Code session for read-only investigation (pods, logs, events, cloud
descriptions), next to the coder tab of a line of work. Design: personal-memory
`projects/jarvis/decisions/orca-agent-environment.md`.

## Install (a session-fixes round, rollback-able)

```sh
python3 scripts/session-fixes.py --ops-role --ops-config ops/ops-config.json            # dry run
APPLY=1 python3 scripts/session-fixes.py --ops-role --ops-config ops/ops-config.json    # prints the rollback ts
APPLY=1 python3 scripts/session-fixes.py rollback <ts>
```

Ops role only (no other round): every `--no-*` flag turns off the default pieces (merge denies,
ci-guard hook and map, git write rules incl. config.worktree, git include, gh dirs, Edit/Write
conversion and mirrored repo denies such as `Edit(**/.env.*)`, preamble gate); the opt-in rounds
(`--env-templates`, `--env-reads`, `--scope-guard-globs`, `--golangci-cache`, ...) are simply not
passed. Only the ops files and the listed companies' settings change (tested in
`tests/test-session-fixes.sh`, "narrowed install"):

```sh
NO="--no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate"
python3 scripts/session-fixes.py $NO --company cryptospace --company cincel --ops-role --ops-config ops/ops-config.json
```

Per company listed in the config it writes:

| File | Mode | What |
|---|---|---|
| `~/.claude/company-bin/<co>/ops-claude` | 555 | wrapper: company launcher, `--permission-mode acceptEdits`, ops settings, role prompt |
| `~/.claude/company-bin/<co>/ops/ops-guard.py` | 555 | PreToolUse hook (below) |
| `~/.claude/company-bin/<co>/ops/ops.md` | 444 | role file (the soul): mission, plan + Enrique's approval, never, escalate, KHQ audit line |
| `~/.claude/company-bin/<co>/ops/kubectl-ro` | 555 | pinned read-only kubectl, only with a kube pointer |
| `<company>/.claude/ops-settings.json` | 444 | company settings + ops overlay |

The company settings get `Edit(<ops-settings>)` and `denyWrite` for it.

## The overlay

* `allow`: replaced by the ops list only: `kubectl get/describe/logs/top/version/api-resources`,
  `kubectl-ro`, and with an AWS pointer `aws * describe-*|list-*|get-*`, `aws s3 ls`, `aws logs
  tail|filter-log-events`. The coder allow lists (npm, pnpm, Crisol docs) are not carried over.
* `deny`: every company deny, plus kubectl mutating verbs (apply, create, delete, edit, patch,
  replace, scale, rollout, exec, attach, cp, port-forward, proxy, run, label, debug, ...), Secrets
  in get/describe, identity overrides (`--kubeconfig`, `--context`, `--token`, `--as`, `--server`,
  `--raw`), AWS secret and credential calls (Secrets Manager, SSM parameters, STS, `eks get-token`,
  `ecr get-login*`, KMS decrypt, configure/sso/login, `--profile`, `--endpoint-url`), `git push`,
  `git merge`, `gh pr merge`, `glab mr merge`. The company `Bash(kubectl *)` / `Bash(aws *)` deny
  is lifted only when that pointer is configured.
* File rules are `Read(...)` and `Edit(...)` only. There are no `Write(...)` rules: Claude Code
  never matches Write deny rules, Edit covers writes.
* Credentials: `~/.company-env/<co>` is closed in the sandbox (`denyRead`) and every file in it
  except the read-only pointers gets a `Read` deny; `~/.aws` and `~/.kube` are closed. Only the
  pointer files are re-opened with `allowRead`.
* Network: the API host(s) from the config are added to `allowedDomains`.
* `defaultMode: acceptEdits`, and the ops-guard hook is appended to the company hooks.

## ops-guard

Checks every simple command (after `;`, `&&`, `||`, `|`, `&`, inside `sh -c`, `bash -c`, `eval`,
through `env`, `command`, `exec`, `time`, `nohup`, `timeout`, `xargs`, `watch`, `sudo`), plus a
backstop over the raw text for heredocs and `$(...)`, and refuses: kubectl other than read verbs,
Secrets, identity overrides; aws other than reads, secret and credential calls; push and merge;
paths into `~/.company-env`, `~/.aws`, `~/.kube`. It is a guard rail: the boundary is the
read-only cluster identity and the read-only AWS role. Tests: `tests/test-ops-guard.sh`.

## The config (pointers only)

```json
{"cryptospace": {"kube": {"kubeconfig": "kubeconfig-readonly", "context": "cryptospace-readonly",
                          "api_hosts": ["<eks-host>"]}},
 "cincel": {}}
```

* `kube.kubeconfig` is a file name in `~/.company-env/<co>/`. The full `kubeconfig` is refused
  unless `accept_full: true`.
* `aws.profile` + `aws.config` (a file in the env folder) + `aws.hosts`. A profile whose
  `sso_role_name` / `role_arn` looks like admin, power user, full access or owner is refused.
* `{}` gives an ops session with no cluster or cloud access (investigation of code, CI and docs).
* Nothing in this round creates identities, kubeconfigs or tokens. For Cryptospace see
  `ops/cryptospace/README.md`.

## Opening it (Orca)

```sh
orca terminal create --worktree path:<abs worktree> --title ops --command ~/.claude/company-bin/<co>/ops-claude --json
```

`ops-claude --ops-dry-run` prints what would start (worktree, settings, role, kube and AWS
pointers, ready or not) and exits non-zero when not ready. `ops-claude --version` runs
`claude --version` through the launcher. The wrapper refuses to start outside the company's
folders, drops every token and cloud variable from the environment, and pins `KUBECONFIG`,
`AWS_PROFILE` and `AWS_CONFIG_FILE` to the pointers (or `/dev/null`).

## kubectl exec (round 18, Cryptospace only)

With an `exec` block in the Cryptospace config entry, kubectl exec into `cryptospace` becomes an
ask that Enrique approves per exact command, through the pinned
`~/.claude/company-bin/cryptospace/ops/kubectl-exec` and a separate exec-only identity. Raw
`kubectl exec` and every other write verb stay denied; CINCEL is unchanged. The exec
ServiceAccount is not applied (it needs Enrique's yes). See [ops-exec.md](ops-exec.md).
