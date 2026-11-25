# Review: allow-list or deny-list for everyday work

Status: phase 1 (scope and inventory). Date: 2026-11-25. Base: `main` at `cd31cc5`. Unmerged
branches read: round 17 at `aebe728`, round 18 (PR #14) at `57bf9a4`.

Question from Enrique: "we are maybe not doing the right approach by allowing things as we do but
rather we should deny what we def do not want instead". The review compares today's approach
with a deny-list for everyday work, and keeps a strict allow or ask list for production, secrets
and merges.

## How this inventory was made

- Source: this repository only (the template), plus `git log` and `git show` on the remote branches.
  No live file was opened: no settings, `.envrc`, `.mcp.json`, token, kubeconfig or company folder.
- The repository holds almost no per-company data. Company names, folders, hosts, allow lists and
  CI policies live in `companies.json` or `~/.claude/company-map.json` on the Mac. Those items are
  marked **needs live check**.
- Two install paths exist, and they do not produce the same result:
  - `install.sh` + `lib/generate.py`: a fresh install under `~/.config/company-isolation/`.
  - `scripts/session-fixes.py`: rounds applied to the hand-built install under `~/.claude/`
    (company map, launcher, hooks, `<company>/.claude/settings.json`). The Mac uses this path
    (the round 17 notes say "found on the Mac").
- Rounds 6 and 7 have no label in the repository. They are inferred from the commit order.

## 1. Settings per company

### 1.1 The approach today, by layer

The setup is not one allow-list. Each layer has its own default.

| Layer | Default today | Type | Where |
|---|---|---|---|
| Bash permission prompt | No prompt when the command runs in the sandbox (`autoAllowBashIfSandboxed`) | Deny-list (deny and ask rules are the exceptions) | user settings |
| Shell file reads | Everything is readable except the denied paths; a company re-opens its own folders | Deny-list, with all company folders denied by default | `sandbox.filesystem.denyRead`, `allowRead` |
| Shell file writes | Only the session folder, `$TMPDIR` and listed paths | Allow-list | `sandbox.filesystem.allowWrite`, `denyWrite` |
| Network from the shell | Only listed hosts (`strictAllowlist: true`) | Allow-list | `sandbox.network.allowedDomains` |
| Unix sockets | None. No `allowUnixSockets` anywhere; the docs forbid the Docker socket | Allow-list, empty | sandbox |
| Commands outside the sandbox | None (`allowUnsandboxedCommands: false`), except exact paths in `excludedCommands` | Allow-list | user and company settings |
| File tools (Read, Edit, Write) | Allowed unless a `Read(...)` or `Edit(...)` deny matches. Claude Code applies the same denies to the shell sandbox. | Deny-list | `permissions.deny` |
| MCP servers | Only the company memory server and the shared allowlist (`--strict-mcp-config`, `allowedMcpServers`) | Allow-list | launcher and company settings |
| WebFetch, WebSearch | Open (a known gap in the README) | No list | none |

### 1.2 Baseline for every session (user settings)

From `baseline()` in `lib/generate.py`. Counts use `examples/companies.example.json`.

| Item | Content |
|---|---|
| Sandbox switches | `enabled`, `failIfUnavailable`, `allowUnsandboxedCommands: false`, `autoAllowBashIfSandboxed: true` |
| `denyRead` | 12 credential stores (`~/.ssh`, `~/.aws`, `~/.kube`, `~/.company-env`, gh and glab config, Docker config, `~/.terraform.d`, `~/.netrc`, `~/.git-credentials`, Keychains), 5 Claude state paths, `~/orca`, the Orca app folder, and every company folder |
| `allowWrite` | 10 package caches. With `--pnpm-locks`: 4 pnpm lock folders in `/tmp` (2 spellings each) |
| `denyWrite` | `~/.company-env`, the isolation config folder |
| Network | 8 package registries, `allowLocalBinding`, mach lookup for `trustd` |
| Env vars hidden | `COMPANY_MEMORY_TOKEN`, `ORCA_AGENT_HOOK_TOKEN` |
| `excludedCommands` | `docker *` (runs outside the sandbox, always asks) |
| `permissions.ask` (7) | 4 force-push forms, push to `main`, push to `master`, `docker *` |
| `permissions.deny` (45 + plant rules) | Read and Edit on the credential stores (24), the Orca folder (2), Claude state (10); Edit on `~/.gitconfig`, `~/.config/git`, `~/.zshrc`, the isolation folder (4), hooks and user settings (3); merge denies (2); 2 Edit denies per company folder for `.claude/settings*.json` and `.envrc` |
| Hooks (PreToolUse, `onFailure: block`) | `company-guard.py` on Read, Edit, Write, MultiEdit, NotebookEdit, Glob, Grep, Bash; `ci-guard.py` on Bash |
| Hook (SessionStart, hand-built install) | personal-memory preamble with the company gate |

### 1.3 Each company session (company settings)

From `company_settings()` in `lib/generate.py`, plus what the session-fixes rounds add.

| Item | Content | Source |
|---|---|---|
| `allowRead` | `~/.company-env/<co>` and the company's folders | generate |
| `allowWrite` | golangci-lint cache; each own repository's `.git`; the gh config folder | generate, rounds 1 to 5, round 13 |
| `denyWrite` | `.git/hooks`, `config`, `config.worktree`, `modules` per repository; `~/.claude/company-bin`; the Crisol templates; nested companies | generate, rounds 5 and 9 |
| Network | the git host (GitHub: 3 hosts), `allowed_hosts`, the memory host, the GitHub Actions log host | generate, round 6 |
| `permissions.allow` | none by default. Opt-ins: `kubectl-ro`, `allowed_commands`, 4 Crisol artifact Edit rules, the `--company-allows` rules | generate, rounds 11 and 12 |
| `permissions.ask` | 2 per unsandboxed helper (full path and bare name) | rounds 5, 9, 14, 16 |
| `permissions.deny` | other companies' folders (Read and Edit each); `denied_tools` as `Bash(<tool> *)`; 9 MCP exec tools; 10 `.git` Edit rules; 18 secret-file rules; `.husky` per checkout; 13 env Edit rules; 13 guard denies (`rm -rf` forms, `git reset --hard`); `company-bin` and Crisol templates | generate, rounds 8, 9, 11, 12 |
| `excludedCommands` | exact absolute path of each unsandboxed helper, and `path *` | rounds 5, 9, 14, 16 |
| MCP | `allowedMcpServers`, `disableClaudeAiConnectors`, `claude-in-chrome` denied, parents' memory servers disabled | generate |
| Launcher | `--settings`, `--mcp-config`, `--strict-mcp-config`, `--no-chrome`, session git config, `GH_CONFIG_DIR`, `CLAUDE_COMPANY`, `company-bin` first on `PATH` | generate, rounds 1 to 7 |

### 1.4 What differs per company

| Company | Known from the repository | Needs live check |
|---|---|---|
| Cryptospace | Nested in Kavori's folder (CHANGELOG example `kavori/cryptospace`). `core-pytest` (round 14) and `core-just` (round 16): 4 more `excludedCommands`, 4 more ask rules, `.envs` Read and Edit denies. `kubectl-ro` pinned to a read-only kubeconfig, `Bash(kubectl-ro*)` allow, the EKS API host, the full kubeconfig hidden. Ops role with a kube pointer and no AWS (round 15). Read-only ServiceAccount `kube-system/claude-readonly` in 3 namespaces. Round 18 (not merged): exec as an ask in the ops session, with a separate exec identity. | Hosts, `denied_tools`, allow list, `ci_jobs`. The `kubectl-ro` wiring came from a script outside this repository (`~/agent-isolation-kubectl-ro/`). |
| CINCEL | Ops role with no cluster or cloud access (`{}` in `ops/ops-config.json`). | Everything else. |
| Kavori | Parent of Cryptospace: its shell cannot read or write the nested folder. Owns this repository. | Everything else. |
| Personal (Jarvis) | Company id `personal`. The only company that keeps the personal-memory preamble. | Everything else. |
| ITG | No mention in the repository. Gets the uniform template. | Everything. |
| Termoapp | No mention in the repository. Gets the uniform template. | Everything. |
| Others | None named in the repository. | The company list. |

Bellwether is out of scope.

### 1.5 The ops session (round 15, separate settings file)

`<company>/.claude/ops-settings.json` is the company settings plus an overlay.

| Item | Content |
|---|---|
| `allow` | Replaced. 8 kubectl read rules (`get`, `describe`, `logs`, `top`, `version`, `api-resources`, `kubectl-ro`). With an AWS pointer: 6 read rules. No coder allows. |
| `deny` | All company denies, plus 88 rules: 26 kubectl mutating verbs in 2 forms, Secrets and config (9), identity flags (9), AWS secret and credential calls (14), `git push`, `git merge`, both merges (4). Plus Read denies on every file in `~/.company-env/<co>` except the pointers. |
| Sandbox | `~/.company-env/<co>`, `~/.aws`, `~/.kube` closed; only the pointer files re-opened; the API host added. |
| Mode and hook | `acceptEdits`; `ops-guard.py` appended. |
| Launcher | `ops-claude` drops every token and cloud variable, and pins the read-only pointers. |
| Round 18 (Cryptospace, not merged) | 1 more ask rule and 2 more `excludedCommands` for `kubectl-exec`; Edit deny and `denyWrite` for `~/.claude/ops-audit`; Read and Edit denies for the exec kubeconfig. `allow` is unchanged. |

## 2. session-fixes rounds 6 to 17

ALLOW loosens. DENY tightens. NARROW makes an existing deny smaller.

| Round | Flag | What it added | Direction |
|---|---|---|---|
| 6 (inferred) | `--gh-actions-logs` | One host for `gh run view --log`. The blob host for job logs stays closed. | ALLOW |
| 7 (inferred) | `--worktree-git` | Session git defaults, so new branches work with `.git/config` locked. Removes stale `config.worktree` write denies. | ALLOW |
| 8 | `--husky-scope`, `--env-templates`, `--nested-envrc` | `.husky` deny at repository roots only. Explicit secret env list replaces `.env.*`. Nested `.envrc` files get the isolation exports. ci-guard treats heredoc bodies as data. | NARROW, NARROW, DENY |
| 9 | `--crisol-helpers` | `crisol-sync` and `branch-upstream` outside the sandbox, ask every run. Write and Edit denies on `company-bin` and the Crisol templates. | ALLOW by helper, plus DENY |
| 10 | none | ci-guard: fewer false prompts (`$VAR`, interpreter heredocs). Restart hint in helpers. Report of repository `.env` rules. | NARROW |
| 11 | `--env-reads`, `--pnpm-locks`, `--watchman-off`, `--crisol-artifacts` | Secret-file Read and Edit denies in every company. 4 pnpm lock folders writable. Watchman stub. 4 Edit allows for `docs/ai`. Husky hooks copied into worktrees. | DENY, ALLOW, workaround, ALLOW, ALLOW by helper |
| 12 | `--company-allows`, `--guard-denies`, `--guard-skip` | Repository allow lists move into the company settings, each rule validated. 13 Bash denies for `rm -rf` forms and `git reset --hard`. | ALLOW, DENY |
| 13 | `--scope-guard-globs`, `--golangci-cache` | Dead `Write(...)` denies become `Edit(...)`. ci-guard crash fix. Per-folder plant-file denies replace `//**/` globs. Lint cache writable. Public env files stay readable. | DENY, fix, NARROW, ALLOW, NARROW |
| 14 | `--cryptospace-core-pytest` | Compose pytest helper outside the sandbox. `.envs` Read and Edit denies. | ALLOW by helper, plus DENY |
| 15 | `--ops-role --ops-config` | Ops role: `ops-claude`, the overlay, `ops-guard`, read-only pointers. | New role: allow-list plus 88 denies |
| 16 | `--cryptospace-core-just` | DB-backed `just` recipes and Crisol capture outside the sandbox. `.envs` denies in absolute form. | ALLOW by helper, plus DENY |
| 17 | (same flags as 13) | Not merged: `origin/feat/r13-launcher-golangci-and-plant-globs`. Lint cache variable set in the launcher, not `.envrc`. Plant-file denies bounded with a cap, after round 13 wrote about 33,000 rules to the user settings. | Fix of round 13 |
| 18 | `--ops-role` with an `exec` block in `--ops-config` | Not merged: PR #14, `origin/feat/r18-ops-exec-ask` at `57bf9a4`. Cryptospace ops session only: `kubectl exec` into the `cryptospace` namespace changes from a hard deny to an ask per exact command, through the `kubectl-exec` wrapper. See section 2.1. | ASK (loosens a deny), plus DENY for wall sessions |

Narrowing flags:

- `--company CO` limits a run to the named companies.
- `--no-merge-deny`, `--no-ci-hook`, `--no-git-write`, `--no-git-include`, `--no-gh-dir`,
  `--no-edit-deny`, `--no-preamble-gate` turn off the default parts, so one round can run alone.
- `--guard-skip CO` leaves one company out of `--guard-denies`.
- Every run is a dry run unless `APPLY=1`. `rollback <ts>` restores the backups.

### 2.1 Round 18: kubectl exec as an ask (PR #14, not merged, not applied)

Request from Enrique on 2026-11-25 17:00: exec "should be allowed under explicit permission".
First use: one production flag change for one member.

| Question | Answer |
|---|---|
| What changes | In the Cryptospace ops session only, `<company-bin>/cryptospace/ops/kubectl-exec -n cryptospace [-c CTR] [-i] deploy/NAME -- COMMAND` becomes possible. Raw `kubectl exec`, every other write verb, every other namespace and CINCEL stay as in round 15. |
| Allow, ask or deny | **Ask**, in two layers: the permission rule `Bash(<wrapper>*)` in `ask`, and `ops-guard --exec-config`, which answers ask for one accepted command shape and deny for every other form. Nothing is added to `allow`. |
| Accepted shape | The whole Bash command is one call to the wrapper's absolute path, with `-n cryptospace` once, optional `-c` and `-i`, one target, `--` and a command. No operators, variables, globs or other flags. At most one quoted heredoc as stdin. |
| Credential | A separate exec identity: `~/.company-env/cryptospace/kubeconfig-exec` (600), context `cryptospace-exec`, a bound token for ServiceAccount `kube-system/claude-ops-exec`, 1 hour by default, minted outside sessions by `renew-exec-token.sh` with the admin SSO profile. The session's `KUBECONFIG` stays the read-only token, which cannot exec. |
| Who can read the credential | Only the wrapper. Its exact path is in the ops `excludedCommands`. The file stays closed in the sandbox and has Read and Edit denies in the ops and the normal Cryptospace settings. |
| Cluster RBAC needed | `ops/cryptospace/exec-serviceaccount.yaml`: the ServiceAccount, plus a Role and RoleBinding in `cryptospace` only: `pods/exec` create and get, `pods` get and list, `deployments` get. No Secrets, ConfigMaps, attach, port-forward or writes on objects. **Not applied.** It needs Enrique's own yes, separate from the merge. |
| Wall sessions | Normal Cryptospace settings get 2 Bash denies for the wrapper, Read and Edit denies for the exec kubeconfig, and `denyRead` for it. |
| Fail-closed points | No exec kubeconfig or an expired token: the wrapper stops. A guard error: deny. An `exec` block for another company or namespace: session-fixes refuses the run. |
| Audit | One line per call in `~/.claude/ops-audit/cryptospace-exec.log` (target, container, command words). The folder is write-denied to the session. |

Two points for phase 2 (my observations, not from the PR):

- The identity can exec, which is more than it looks: a shell in a pod can read that pod's
  environment and mounted secrets and reach the database. The manifest says so. The controls that
  remain are the ask, the 1 hour token and the namespace.
- The audit line does not hold stdin. For `python manage.py shell <<'PY'` the change itself is in
  the heredoc, so the log records that a shell ran, not what it did. Also, an ask is answered at a
  terminal prompt, and `docs/orca-agent-environment.md` describes how an outside agent answers
  prompts with `orca terminal send`. The role file forbids that for approvals, but no rule enforces it.

## 3. Helpers

| Helper | What it does | Sandbox | Prompt | What it can reach |
|---|---|---|---|---|
| `core-just` (Cryptospace) | 5 fixed recipes and `capture`, each as one `docker compose run --rm -T --no-deps django ...` | Outside | Ask, every run | The Docker socket, for that one command form. The running core stack's network. Env files of the main checkout (values redacted). Writes Crisol evidence. |
| `core-pytest` (Cryptospace) | `docker compose run ... pytest` with allowlisted arguments | Outside | Ask, every run | The Docker socket, for that one command form. No database start. |
| `orca-session` | `list`, `create`, `open`, `hooks` for the company's own repositories | Outside | Ask, every run | The Orca CLI and runtime file (token redacted). Own company folders only. |
| `crisol-sync` | Runs the installed Crisol sync (check by default) | Outside | Ask, every run | `.claude/skills/crisol-feat` and `.claude/agents` in an own-company repository. No git. |
| `branch-upstream` | Sets 2 keys in a repository's `.git/config` | Outside | Ask, every run | `branch.<b>.remote` and `branch.<b>.merge`, nothing else. |
| `docker` | Any docker command | Outside | Ask, every run | Everything. A container can mount the host. |
| `kubectl-exec` (Cryptospace ops session, round 18, not merged) | One `kubectl exec` into the `cryptospace` namespace with a pinned exec kubeconfig, context and namespace | Outside | Ask, every run, and `ops-guard` checks the command shape | The cluster API with the exec identity. A shell in one pod of one namespace. Writes an audit line. |
| `kubectl-ro` | `get`, `describe`, `logs`, `top`, `version` with a pinned kubeconfig and context | Inside | None (allow rule) | The cluster API host. A guard rail: the read-only cluster identity is the boundary. |
| `bb-pipelines` | Bitbucket Pipelines viewer, GET only | Inside | None | `api.bitbucket.org` with the company token. |
| `watchman` stub | Exits 1, so jest and metro use their own crawler | Inside | None | Nothing. |
| `token-helper.sh` | Git credential helper | Inside | None | Prints the company git token from the session environment. |
| `ops-claude` | Starts the ops session in its own Orca tab | It is a launcher; the session it starts is sandboxed | Session runs in `acceptEdits` | Read-only kubeconfig and AWS profile pointers. No git token. |
| `claude` wrapper, `claude-investigate` | Start a company session, or a research session with open web and no company data | Launchers | None | Company settings and MCP file, or neither. |
| Hooks (`company-guard`, `ci-guard`, `ops-guard`) | PreToolUse checks on the command text | Outside (hooks are never sandboxed) | They produce deny or ask | Read the company map. |

All unsandboxed helpers share one pattern: mode 555 in `~/.claude/company-bin/<co>/`, exact path in
`excludedCommands`, an ask rule for the path and the bare name, write and Edit denies on the folder,
and a check that the target is inside the session's own company. A compound command, pipe, redirect
or env prefix keeps the helper in the sandbox, where it fails.

## 4. Hard denies

| Deny | Rule | Scope | Second layer |
|---|---|---|---|
| Merges | `Bash(glab mr merge*)`, `Bash(gh pr merge*)` | Every session | Merge allow rules are removed. `allowed_commands` and `--company-allows` refuse them. The GitLab token has no Merge or Approve permission. |
| aws | `Bash(aws *)` from `denied_tools` | Per company | session-fixes never adds it. It only reports "Bash(aws*) deny yes or NO". Lifted only in the ops overlay with an AWS pointer. **Needs live check per company.** |
| Other cloud tools | `Bash(kubectl *)`, `helm`, `tofu`, `terraform` from `denied_tools` | Per company | `kubectl_readonly` forces the kubectl deny. |
| Credential stores | Read and Edit on 12 paths | Every session | Sandbox `denyRead`; `~/.company-env` in `denyWrite`. |
| Other companies | Read and Edit on each foreign folder | Per company | Sandbox `denyRead`; `company-guard` hook. |
| Claude state | `~/.claude.json*`, backups, history, transcripts | Every session | Sandbox `denyRead`. |
| Self-modification | Edit on the gitconfig, `~/.zshrc`, hooks, settings, `.envrc`, `.claude/settings*.json`, `.husky`, `.git` hooks, config and modules, `company-bin`, Crisol templates, ops settings | Every session or per company | Sandbox `denyWrite` for most. |
| Secret files | 9 names (Read and Edit), 13 env names (Edit), untracked env files per path, `.envs/**` for Cryptospace | Per company | Claude Code also applies Read and Edit denies in the sandbox, so the shell is covered. That is also why a broad glob breaks `git status` and `pnpm install`. |
| Destructive commands | 12 `rm -rf` forms, `git reset --hard*` | Per company (round 12) | None. A prefix match on the command text. |
| MCP exec tools | 9 tools of `mobile`, `playwright`, `metro-mcp` | Per company | The MCP allowlist. |
| Never pre-approved | `rm`, `sudo`, shells, `curl`, `ssh`, cloud tools, `git push`, `git reset`, `git config`, merges, `gh auth`, `docker run` and `exec` | Validator of `--company-allows` | Run stops before writing. |
| Ops session | 88 rules (section 1.5). Raw `kubectl exec` stays in this list after round 18. | Ops settings only | `ops-guard`; the read-only identity. |
| Exec wrapper and exec kubeconfig (round 18, not merged) | 2 Bash denies for `kubectl-exec`, Read and Edit denies for `kubeconfig-exec` | Normal Cryptospace sessions | Sandbox `denyRead`; the wrapper is on `PATH` only in the ops session. |

Not denies, but always ask: force push, push to `main` or `master`, `docker`, every unsandboxed
helper, and every CI job start outside `no_prompt_repos` (ci-guard).

Claude Code built-in limits that no setting changes: no writes to `.claude/skills`, `.claude/agents`,
`.claude/commands`, `.vscode/`, `.idea/`, `.mcp.json` or shell rc files; no new `.git/worktrees`
entry once a repository has a worktree.

## 5. Friction log

| # | What was blocked | Cause | Fix | Kind |
|---|---|---|---|---|
| 1 | Clone into the scratchpad: "could not read Username" | Git token config applied only inside company folders | Session git config in the launcher | Config |
| 2 | `git fetch` and commit from a worktree: `.git/FETCH_HEAD` not permitted | Write allow-list | `.git` in `allowWrite`, hooks and config in `denyWrite` | New allow |
| 3 | `gh` could not read its config | Credential deny | Per-company `GH_CONFIG_DIR` | New allow |
| 4 | SSH remotes fail | `~/.ssh` denied | `--https-orgs`, or left pending | Config, part left blocked |
| 5 | Sessions cannot drive Orca | Orca folder and socket closed | `orca-session` helper | New helper |
| 6 | Bitbucket pipelines not visible | No tool | `bb-pipelines`, sandboxed | New helper |
| 7 | ci-guard prompts on read-only `gh` and `glab` calls (4 rounds of fixes) | Hook reads command text | Hook refined | Guard tuning |
| 8 | `gh run view --log` | Network allow-list | One host added; blob host left closed | New allow, part left blocked |
| 9 | `git worktree add -b`, `checkout -b` from a remote branch | `.git/config` locked | Session git defaults; `branch-upstream`. `branch -u` still fails | Config and helper |
| 10 | `pnpm install` EPERM | `//**/.husky/**` deny matched `node_modules` | Deny per checkout | Narrowed deny |
| 11 | `.env.example` not editable; `git status` EPERM; lint-staged and `expo lint` fail | `.env.*` wildcard denies, also committed in repositories | Explicit secret list; repository cleanup PRs still open | Narrowed deny |
| 12 | Session below a nested `.envrc` got no company settings | direnv loads the nearest file | `--nested-envrc` | Config |
| 13 | `crisol-sync --write` | Built-in protection of `.claude/skills` | `crisol-sync` helper | New helper |
| 14 | pnpm lock error in `/tmp` | Write allow-list | 4 folders added | New allow |
| 15 | jest and metro stop on watchman | Sandbox | Stub; state folder left closed | Workaround |
| 16 | Background subagents cannot show a prompt for `docs/ai` writes | Edit prompt | 4 Edit allows | New allow |
| 17 | No husky hooks in worktrees | `.git/config` locked | `orca-session` copies `.husky/_` | Helper |
| 18 | Repository deny rules win and become sandbox denies (`state.json` blocks `crisol-state`) | Committed `permissions` blocks | Allows moved to the company (round 12); repository cleanup | Moved rules |
| 19 | `pnpm install` EPERM when a package ships `.claude/settings.local.json` | `//**/` plant-file globs | Per-folder rules, which then wrote about 33,000 rules; bounded in round 17 (not merged) | Narrowed deny |
| 20 | ci-guard crash (`IndexError`) blocked Bash | Hook bug with `onFailure: block` | Map fallback | Fix |
| 21 | golangci-lint cache | Write allow-list | Cache folder allowed | New allow |
| 22 | Cryptospace `just pytest`: Docker socket refused | No unix sockets | `core-pytest` helper | New helper |
| 23 | Cryptospace DB-backed recipes and Crisol capture (KYC blockers B-1, B-2) | Same | `core-just` helper | New helper |
| 24 | Pods and logs for investigation | kubectl and aws denied | `kubectl-ro`, read-only ServiceAccount, ops role | Helper and new role |
| 25 | Packages that ship `.vscode/`, `.idea/`, `.mcp.json` | Claude Code built-in | Install outside the session | Left blocked |
| 26 | `git worktree add` once a repository has a worktree | Claude Code built-in | `orca-session create` | Helper |
| 27 | `diff -`, `diff <(...)` | Sandbox built-in | Use `git diff --no-index` or temp files | Left blocked |
| 28 | Helper in a compound command, or in a session older than the helper | `excludedCommands` matches the whole command, loaded at start | Run alone by full path; restart the session | Left blocked |
| 29 | Read-only EKS token expires after 24 hours | EKS cap | Renew outside the session, daily | Left blocked |
| 30 | KHQ MCP 404 "tenant (none)" | Wrong board key | Docs on an unmerged branch | Docs |
| 31 | This review: Bash cannot read its own Orca worktree, so `git status` and `git commit` fail there | `~/orca` is in the baseline `denyRead`, and this session has no company `allowRead` for the folder | None. Files were read with the Read tool and history from the shared `.git`. | Left blocked |
| 32 | Ops session could not run `kubectl exec` for an approved production change | Hard deny in the ops overlay, and the read-only identity cannot exec | Round 18: ask per exact command through `kubectl-exec` with a separate exec identity. PR #14 is not merged and the ServiceAccount is not applied, so it is still blocked today | New helper and ask, pending |

Counted by kind (32 entries):

| Kind | Entries | Would a deny-list for everyday work remove it? |
|---|---|---|
| Allow-list miss (path, host or socket not listed) | 2, 3, 8, 14, 21, 22, 23, 24, 31 | Yes for most, if the deny-list is in the sandbox. Entries 22 to 24 touch Docker and cloud access, which are not everyday. |
| Deny rule too broad | 10, 11, 18, 19 | No. Deny rules caused these. |
| Deliberate lock (`.git/config`, Orca, `~/.ssh`, exec) | 4, 5, 9, 17, 32 | No, unless the lock is dropped. Round 18 turns one lock into an ask. |
| Claude Code built-in | 13, 25, 26, 27, 28 | No. |
| Guard hook false prompts or crash | 7, 20 | No. |
| Config, tooling or other | 1, 6, 12, 15, 16, 29, 30 | No. |

## 6. Rough counts

Permission rules that the template generates. Path-dependent rules are shown as letters: F is the
number of foreign company folders, H the repositories with husky, P the folders with plant-file
rules, S the untracked secret files, A the rules in the live `--company-allows` file.

| Scope | allow | ask | deny |
|---|---|---|---|
| User settings (every session) | 0 | 7 | 45 + 2P |
| Company settings from `generate.py` | 0 | 0 | 42 + 2F + H |
| Added by session-fixes, all flags on | 4 + A | 6 | 24 + 2S |
| **One company session, total** | **4 + A** | **13** | **111 + 2F + H + 2P + 2S** |
| Cryptospace | 5 + A | 17 | 118 + the same terms |
| CINCEL | 4 + A | 13 | 112 + the same terms |
| ITG, Kavori, Personal, Termoapp | 4 + A | 13 | 111 + the same terms |
| Ops session (Cryptospace, kube only) | 8 | 17 | about 210 + the same terms |
| After round 18 (not merged): Cryptospace | 5 + A | 17 | 123 + the same terms |
| After round 18 (not merged): Cryptospace ops session | 8 | 18 | about 214 + the same terms |

Sandbox entries for one company session: 6 `excludedCommands` for helpers plus `docker *`
(Cryptospace: 10 plus 1), 8 registries plus the company hosts, 10 cache paths plus about 10 more
write paths, about 20 read denies plus the other company folders, 0 unix sockets.

What the counts show:

- By rule count the permission layer is a deny-list: more than 110 deny rules, 13 ask rules and
  about 4 fixed allow rules per company.
- The allow-lists are in the sandbox (writes, network, sockets, unsandboxed commands) and in the
  MCP list. The 5 unsandboxed helpers exist because of those allow-lists. Round 18 adds a sixth,
  `kubectl-exec`, in the ops session.
- Round 18 adds no allow rule: 1 ask and 4 denies in the ops settings, 5 denies in the normal
  Cryptospace settings. A loosening still arrives as more deny rules than anything else.
- The live numbers can differ a lot. Round 13 wrote about 33,000 plant-file rules to the user
  settings on the Mac, and round 17, which bounds them, is not merged.

Needs live check:

- The company list, folders and nesting; `denied_tools` per company, with the aws deny.
- Which rounds and flags were applied, and to which companies (`~/.claude/session-fixes/<ts>.json`).
- Whether round 17 was applied, and the current size of the user `permissions.deny`.
- Whether the hand-built install has the MCP exec-tool denies and the `company-guard` hook. session-fixes does not add them.
- The `--company-allows` file, the CI policy, `--guard-skip` and `--https-orgs` values.
- Real allow, ask and deny counts per company.
- Repositories that still commit a `permissions` block.

## Framing questions

1. **Which layer is the question about?** The Bash prompt and file reads already work as
   deny-lists. The allow-lists are shell writes, network hosts, unix sockets, unsandboxed
   commands and MCP servers. Which of these five should become a deny-list for everyday work?
2. **Where is the line between everyday and protected?** A possible test: the action stays inside
   the company's own folders, can be undone, uses no credential beyond the company git token and
   has no effect outside the Mac. On which side are Docker, package installs that run scripts, a
   push to a feature branch, a manual CI job and a local database test run?
3. **Can the network be a deny-list at all?** The threat is code sent to an arbitrary host. No
   deny-list can name every host. Is the real choice a wider allow-list, or an ask for each new
   host, and which exfiltration risk is acceptable for everyday work?
4. **How much friction would a deny-list remove?** Of 32 logged blocks, 9 are allow-list misses,
   and 3 of those are Docker or cloud access. 4 were caused by deny rules that were too broad, and
   5 are Claude Code built-ins. Is the main cost the allow-lists, or the number of rules and rounds
   (18 rounds in 4 days, 2 install paths)?
5. **Can each "definitely not" be written as a path, a host or an identity?** The sandbox
   enforces paths and hosts for every child process. A `Bash(...)` deny matches only the start of
   the command text, so `env`, `sh -c` or a full path gets past it. A deny-list is only as strong
   as the layer that holds it.
6. **Should the boundary for production, secrets and merges be the identity, not the rules?**
   Examples today: the GitLab token without Merge permission, the read-only ServiceAccount, no
   admin keys in `~/.company-env/<co>`. Round 18 follows the same pattern for a production write:
   a separate identity, one namespace, a 1 hour token, and an ask on top. Which companies have
   such identities, and can local rules loosen where they exist?
7. **Which things must stay closed by default?** A deny-list leaves every new thing open: a new
   company folder, MCP server, host or credential file. Company isolation depends on closed by
   default today. Which categories keep it?
8. **Do the unsandboxed helpers stay?** Each exists so that one socket or path stays closed. If
   everyday work becomes a deny-list, does the Docker socket open for Cryptospace sessions (root on
   the host in practice), or do the helpers and their ask prompts stay as the strict part? And
   for a production write such as round 18's exec, who may answer the ask: only Enrique at the
   terminal, or also an agent that types into it?
