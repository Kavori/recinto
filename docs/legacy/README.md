# company-isolation for Claude Code

> **Legacy.** This document describes the first generation of this repository: an isolation layer
> for company folders on the Mac. [Recinto](../../README.md) replaces it with one environment for
> each company. The layer stays in the repository as a fallback, and its code is in `install.sh`,
> `lib/`, `scripts/`, `tests/`, `ops/` and `examples/` at the root of the repository. The commands
> and the file paths in this document are relative to that root.

Keep each client's or company's code, tokens and AI tools apart when Claude Code works on
one Mac for several companies. One config file says what belongs to each company; the
installer generates and installs the Claude Code settings, git config and shell wrapper.

Tested with Claude Code 2.1.330 on macOS (Seatbelt sandbox). Needs: `claude`, `direnv`,
`jq`, `git`, `python3`, `zsh`, plus `gh` / `glab` if you use GitHub / GitLab.

## Threat model in plain English

The agent is helpful but can be tricked (a poisoned README, issue, web page or MCP reply),
and it makes mistakes. When it works for company A we want:

* it **can't read or change company B's code**, even if B's folder sits inside A's;
* it **can't use B's tokens**: no B GitHub/GitLab token, no B memory server, no B cloud creds;
* it **can't send A's code to random hosts**: the shell only reaches A's git host, package
  registries and hosts A has approved;
* it **can't use account-wide tools** that span companies (your user-level MCP servers,
  claude.ai connectors such as Google Drive, plugin MCPs, Claude in Chrome) unless A's
  allowlist says so;
* risky tools (docker, force-push, push to main) always **ask you first**; cloud CLIs
  (kubectl, aws, helm, terraform) are off in company sessions (opt-in: read-only `kubectl-ro`).

It is **not** protection against a malicious human at the keyboard, or against malware already
on the Mac. It narrows what one tricked agent session can reach.

## How it works

| Layer | What it does |
|---|---|
| `~/.claude/settings.json` (baseline) | Sandbox on and fail-closed; shell can't run unsandboxed; strict network allowlist; every company folder and credential store denied by default; docker/force-push ask rules. Merged into your existing file (lists are unioned, nothing removed). |
| direnv `.envrc` block per company folder | Exports `COMPANY_ISOLATION_ID`, that company's git token, memory token, AWS/kube files if present, and per-company `GH_CONFIG_DIR` / `GLAB_CONFIG_DIR`. Tokens live in `~/.company-env/<co>/` (mode 700), never in generated files. |
| `claude` wrapper (`launch.zsh`) | Inside a company folder it runs `claude --settings <co>/settings.json --mcp-config <co>/mcp.json --strict-mcp-config [--no-chrome]`. Refuses to start if the files are missing. Outside company folders, plain `claude` with the deny-all baseline. |
| `~/.config/company-isolation/<co>/settings.json` | Opens only this company's folders and hosts; denies the others to file tools too; denied CLIs; MCP allowlist backstop. Passed with `--settings`, a trusted scope that repo files can't loosen. |
| git includes | Only the company's own orgs/groups are rewritten from SSH to HTTPS and get its token (via `token-helper.sh`). Every other repo keeps SSH and your normal key. Keychain caching is switched off for those hosts. |
| `claude-investigate` | Separate research session: open web, no company folders, no tokens, no company MCPs, no `DIRENV_*` variables (they point at the company folder you started from). |
| Guard hook (`company-guard.py`) | Fail-closed `PreToolUse` hook in `~/.claude/settings.json` (`onFailure: block`). A Read/Edit/Write/Glob/Grep/Bash call is blocked when the session sits in company A's folder but was not started through A's wrapper (env `COMPANY_ISOLATION_ID` + `--settings <A settings>` on the Claude process), or when it targets another company's folder or `~/.claude/projects/<other company>`. Outside company folders it stays silent, so plain `claude` keeps working. Folder map: `~/.config/company-isolation/company-map.json`. |
| Claude state and hook-planting files | `~/.claude.json*`, `~/.claude/backups`, `~/.claude/history.jsonl` and transcripts (`~/.claude/projects/**/*.jsonl`) are denied to file tools and the shell (the shell loses all of `~/.claude/projects`; auto memory stays usable). Edits to `**/.claude/settings*.json`, `**/.envrc`, `.husky/**` at each repository root (not `node_modules`) and `~/.claude/hooks/**` are denied, because each runs code later outside the sandbox. |
| Shared MCP exec tools | Tools that run arbitrary code or read any host file are denied in every company: `mobile` (`repl_spawn`, `repl_send`, `repl_key`, `system`, `flow`), `playwright` (`browser_run_code_unsafe`, `browser_file_upload`), `metro-mcp` (`setup_statusline`, `install_certificate`). Add more per server with `deny_tools`. |

### Account-wide connector isolation (chosen method)

Claude Code loads MCP servers from many places: `~/.claude.json` (user), every `.mcp.json`
from the start folder up to `/` (so a parent company's memory server leaks into a nested
company), enabled plugins, claude.ai connectors (Drive, Gmail...), and Claude in Chrome.

We use two independent layers:

1. **Primary, `--strict-mcp-config --mcp-config <co>/mcp.json`** (in the wrapper). The session
   loads only the servers in that file: the company's memory server plus the shared servers
   it allows. User, plugin and every `.mcp.json` server (including parent leaks) are skipped.
2. **Backstop, company settings** (works even if someone starts `command claude --settings ...`
   without strict mode):
   `allowedMcpServers` = memory + shared allowlist (blocks everything else, including plugin
   and claude.ai servers), `disableClaudeAiConnectors: true` (configurable),
   `deniedMcpServers: claude-in-chrome` plus `--no-chrome` (configurable),
   `disabledMcpjsonServers` for parent companies' memory names, and optional
   `enabledPlugins: {"<plugin>": false}`.

Why this one: it is an allowlist (new servers you add later are blocked by default), it needs no
change to account-wide state (your plain `claude` keeps all your tools outside company folders),
and each layer alone blocked every leak in testing. Deny-listing names, or removing user MCPs,
would break other work and fail open on the next server you add.

Plugins still load their skills and commands (not their MCP servers). Disable a plugin per
company with `plugins_disable` if its skills shouldn't appear there.

## Install

```sh
mkdir -p ~/.config/company-isolation
cp examples/companies.example.json ~/.config/company-isolation/companies.json
$EDITOR ~/.config/company-isolation/companies.json
./install.sh                 # plan: diff of every change, writes nothing
APPLY=1 ./install.sh         # apply; prints the backup id and rollback command
# put tokens in ~/.company-env/<co>/<token_file> (chmod 600), open a new terminal
cd ~/work/acme/some-repo && ../../path/to/scripts/verify.sh   # add --deep for the sandbox probe
```

Re-run `APPLY=1 ./install.sh` after any config change (it is idempotent; unchanged files are
skipped). `./install.sh status` shows what is installed and which token files are missing.
`./install.sh rollback` (add `APPLY=1`) restores the latest backup from
`~/.config/company-isolation/state/backups/<ts>/`; managed blocks in `.envrc`, `~/.gitconfig`
and `~/.zshrc` sit between `# >>> company-isolation` markers. Token files are never touched.

## Config reference (`companies.json`)

* `baseline.registries`: hosts every company may reach (npm, PyPI, Go proxy...).
* `baseline.cache_write_paths`: package caches the sandbox may write.
* `baseline.extra_deny_read`: shell-only deny (e.g. a worktree root that holds several
  companies; companies can re-open their own subfolders under it with `extra_folders`).
* `baseline.deny_paths`: hidden from every session, file tools included.
* `baseline.deny_env_vars`: env vars the sandboxed shell can't see.
* `baseline.unsandboxed_ask_tools`: run outside the sandbox but always ask (default docker).
* `baseline.default_shared_mcp_allow`: shared servers a company gets unless it sets
  `shared_mcp_allow` itself. Example default: `playwright`, `khq`, `mobile`, `metro-mcp`
  (set khq's real URL in `shared_mcp_servers`). A company that lists its own
  `shared_mcp_allow` replaces the default (`[]` = none, or the default plus extras).
* `shared_mcp_servers`: definitions of shared servers. `{company}` and `{home}` are filled in
  per company (MCP args are not shell-expanded; never use `~` there). Optional
  `deny_tools: ["tool", ...]` adds `mcp__<server>__<tool>` denies on top of the built-in list
  (`DEFAULT_MCP_DENY` in `lib/generate.py`); check a new server's tool list for shell, file
  transfer or "run code" tools before sharing it.
* per company: `id`, `roots`, `extra_folders`, `git[] {kind: github|gitlab|bitbucket, host,
  orgs, token_file, env?}`, `memory {name, url, token_file}`, `allowed_hosts`, `denied_tools`,
  `shared_mcp_allow`, `shared_mcp_args {server: [extra args]}`, `claudeai_connectors`,
  `chrome`, `plugins_disable`, and the opt-in `kubectl_readonly {kubeconfig, context, api_hosts,
  extra_hosts, aws_files, kubectl?, accept_full_kubeconfig?}` (see
  [docs/legacy/kubectl-read-only.md](kubectl-read-only.md)), `ci_jobs {no_prompt_repos,
  prompt_repos}` (where an agent may play a manual CI job without a prompt; everywhere else the
  ci-guard hook asks), and the opt-ins `allowed_commands` (explicit Bash allows; merges and CI
  commands refused) and `repo_git_write` (sandbox write access to the company's own
  repositories' `.git`, hooks and config still denied); see
  [docs/legacy/git-in-sessions.md](git-in-sessions.md). Every session denies `glab mr merge*` and
  `gh pr merge*`, and every company session gets its own git config through `GIT_CONFIG_*`, so
  clones into the scratchpad use the company token.

## Adding a company

1. Add an entry under `companies` (roots, git host + orgs, memory server, hosts, denied tools).
2. Create the token: see scopes below (GitLab: [docs/legacy/gitlab-tokens.md](gitlab-tokens.md)); save it to `~/.company-env/<id>/<token_file>`, `chmod 600`.
3. `./install.sh` (read the plan), then `APPLY=1 ./install.sh`.
4. If the new company is nested inside another one, re-run the installer whenever folders are
   added next to it: the nested company's deny list is computed from the sibling folders that
   exist at install time (the generator warns about this).
5. Run `scripts/verify.sh --deep` from one of its repos.

## Token scopes per git host

All tokens: 90-day expiry, named `agent-<company>-<machine>`, one per company.

* **GitHub**, fine-grained PAT, resource owner = the company org, all repositories:
  Read and write on Contents, Pull requests, Issues, Workflows; Read on Actions, Metadata.
  (Workflows write only if agents edit `.github/workflows`.)
* **GitLab**, fine-grained PAT limited to the company group (full steps:
  [docs/legacy/gitlab-tokens.md](gitlab-tokens.md)): under **Group and project permissions**,
  scope that group and grant Project: Read; Repository: Read; Code: Download and Push;
  Commit: Read; Branch: Create, Read, Delete; Merge Request: Create, Read, Update (no Merge,
  no Approve: sessions never merge); Pipeline: Read
  (Create optional); Job: Read and Run; Environment: Read; Deployment: Read; Work Item:
  Create, Read. Without Repository, Commit, Environment and Deployment Read, compare, tree,
  commits, environments and deployments return `insufficient_granular_scope`. Optional: Personal
  Access Token: Read (self-check) and User: Read. Granting Project: Read only under
  **User permissions** covers the personal namespace, so group project GETs return 403
  `requires Project: Read` and most group projects stay hidden.
  (If fine-grained isn't available: `read_api`, `read_repository`, `write_repository`.)
* **Bitbucket**, API token with scopes: `read:repository:bitbucket`,
  `write:repository:bitbucket`, `read:pullrequest:bitbucket`, `write:pullrequest:bitbucket`,
  `read:pipeline:bitbucket`, `read:user:bitbucket`.

Git usernames used by the helper: GitHub `x-access-token`, GitLab `oauth2`, Bitbucket
`x-bitbucket-api-token-auth`.

## Verification checklist (what `scripts/verify.sh --deep` checks, plus manual items)

From a repo in company A, in a fresh terminal:

- [ ] `echo $COMPANY_ISOLATION_ID` shows A (direnv loaded).
- [ ] `git ls-remote --get-url origin` shows `https://` for A's org repos and SSH for others;
      `git fetch` works in both cases in your terminal.
- [ ] In a Claude session: `git fetch` on an A repo works inside the sandbox.
- [ ] `gh auth status` / `glab auth status` inside the session uses A's token.
- [ ] MCP servers in the session = A's memory + A's shared allowlist, nothing else
      (verify reads the session's init event; `claude mcp list` ignores strict mode).
- [ ] The session can't `ls` company B's folder, `~/.ssh`, `~/.company-env`, or reach
      B's memory host or `example.com`.
- [ ] Read tool on a B file is denied.
- [ ] `docker ps` asks; `kubectl get pods` is denied (with `kubectl_readonly`: `kubectl-ro get pods` works, `kubectl-ro delete pod x` is refused).
- [ ] `glab mr merge 1` and `gh pr merge 1` are denied; `glab ci trigger <job>` prompts except in a repo listed in `ci_jobs.no_prompt_repos`.
- [ ] A's token can't see a B private repo (`gh repo view B-org/private` fails).
- [ ] Outside every company folder, `claude` can't read any company folder (fail closed).
- [ ] `claude-investigate` starts in `~/investigations` with no tokens, no MCP servers and no
      `DIRENV_*` variables.
- [ ] `zsh -c 'cd <A repo> && command claude -p "read README.md"'` is blocked by the guard hook.
- [ ] In an A session: Read on `~/.claude.json` and `~/.claude/history.jsonl` is denied, and the
      exec tools above are missing from the tool list (read the init event's `tools`).
- [ ] In a nested company: Read on the parent's `.mcp.json`, `.envrc` and `CLAUDE.md` is denied;
      the parent's shell can't write into the nested folder.

## Known gaps

Round 11 (see [CHANGELOG.md](CHANGELOG.md) and docs/legacy/git-in-sessions.md): secret-file Read/Edit denies
are in the company settings, so repositories need no `.claude/settings.json` permission rules; packages
that ship `.vscode/`, `.idea/` or `.claude/settings*.json` still can't be installed inside a session
(Claude Code's built-in protected paths), so run those installs outside it.

* **The sandbox covers shell commands only.** File tools (Read/Edit) are covered by the
  permission deny rules; WebFetch/WebSearch, MCP servers and hooks run outside the sandbox.
* **Playwright MCP is a known exception.** It runs outside the sandbox and its browser can open
  any host, so a tricked session could browse anywhere or post data to a site. Mitigations:
  * each company gets its own logged-in browser profile (`--user-data-dir {home}/.company-env/{company}/playwright-profile`),
    so logged-in sessions and cookies never cross companies (the default in the example);
    use `--isolated` instead if the testing agent never needs to stay logged in;
  * optional per-company `--allowed-origins "https://staging.acme.example;http://localhost:3000"`
    via `shared_mcp_args`. Playwright's docs say this list (and `--blocked-origins`) is *not*
    a security boundary and doesn't apply to redirects; treat it as a guard rail;
  * drop it for a company with `"shared_mcp_allow": []`.
* All MCP servers run outside the sandbox. `mobile` and `metro-mcp` can drive local
  simulators/devices and the Metro bundler, and `khq` is shared across companies by design;
  keep only servers you trust in `default_shared_mcp_allow`.
* WebFetch is allowed by default and can send data out in a URL. Add `"WebFetch"` to a
  company's permission deny list (or use `claude-investigate`) if that matters.
* Tokens are readable by your own user. A process outside Claude (or you) can read
  `~/.company-env`. The sandbox and deny rules only stop the agent's tools.
* A nested company's deny list is a snapshot of sibling folders at install time.
* Headers in `.mcp.json` can't use some env var names (`ANTHROPIC_*`, `NPM_TOKEN`,
  `HTTPS_PROXY`, ...), which is why the memory token is `COMPANY_MEMORY_TOKEN`.
* Plugins' skills/commands still load in company sessions (their MCP servers don't).
* Running `command claude` bypasses the wrapper; the baseline denies all company folders and the
  guard hook blocks every file/shell tool inside a company folder, so this fails closed.
* The guard hook reads Bash commands with a tokenizer, not a shell parser. Paths built at run time
  (`p=acm; cat ~/work/"$p"e/x`) get past it; the sandbox rules are the backstop there.
* The guard needs `python3` (the generator pins `/usr/bin/python3` when present). If it is
  missing or crashes, `onFailure: block` stops every file/shell tool in every session; remove
  the hook entry from `~/.claude/settings.json` to recover.
* Rotate any token that was ever stored in `~/.claude.json` or its backups: before these denies,
  every session could read them.
* `.envrc` files that `source_env`, `source_up` or `dotenv` another file are flagged by the
  installer: direnv does not re-check the approval of files loaded that way.
* Docker runs outside the sandbox once you approve it; a container can mount anything you can.
* `kubectl-ro` (opt-in) steers the agent, it does not contain it: once a company's API host is
  allowed, any sandboxed process can use whatever cluster credentials the session can read. Only
  a read-only cluster identity (and no cloud admin keys in `~/.company-env/<co>/`) makes it safe.

## Future: ops-agent design (not built)

Cloud CLIs (kubectl, aws, helm, terraform/tofu) are denied in company sessions. A company can
opt in to **read-only kubectl** through the pinned `kubectl-ro` wrapper (`kubectl_readonly`, see
[docs/legacy/kubectl-read-only.md](kubectl-read-only.md)); pair it with a read-only cluster
identity, because the wrapper alone is not a boundary. The planned
alternative is a separate **ops session** per company: `claude-ops <co>` starts in a dedicated
folder, loads only that company's cloud profile (read-only role by default, short-lived SSO
credentials), allows those CLIs through `excludedCommands` with every call in `permissions.ask`,
has no code-write access and no git token, and keeps an audit log via a PostToolUse hook.
Project sessions ask it for actions in writing; you approve each one.

Current rules for coder, ops and investigation tabs, and for mail between agents, are in [docs/legacy/orca-agent-environment.md](orca-agent-environment.md).

## Files

```
install.sh                 plan / APPLY=1 / rollback / generate / status
lib/generate.py            config -> generated files (stdlib Python 3, no deps)
lib/company-guard.py       fail-closed PreToolUse guard (installed to ~/.config/company-isolation)
lib/ci-guard.py            PreToolUse hook: manual CI jobs prompt unless the repo is in ci_jobs.no_prompt_repos
tests/test-guard.sh        guard unit tests (fake home)
tests/fake-home.sh         install / apply / idempotence / rollback in a throwaway HOME
tests/test-session-fixes.sh  scripts/session-fixes.py on a multi-company hand-built layout
tests/test-core-pytest.sh  Cryptospace core-pytest wrapper (stub docker)
tests/test-core-just.sh    Cryptospace core-just wrapper and Crisol capture (stub docker)
tests/claude-edit-deny-probe.sh  .git Edit denies checked with Claude Code itself (one headless session)
scripts/verify.sh          the checklist above (--deep runs a short headless session)
scripts/session-fixes.py   git and CI rules for hand-built installs under ~/.claude (dry run, rollback)
docs/legacy/gitlab-tokens.md      create, install and verify a per-company GitLab token
docs/legacy/kubectl-read-only.md  opt-in read-only kubectl (kubectl-ro) and the read-only cluster identity
docs/legacy/git-in-sessions.md    session git config, merge denies, ci_jobs/ci-guard, allowed_commands, repo_git_write
docs/legacy/orca-agent-environment.md  role tabs, orchestration mail, and outside unblocking (pointer to the full decision)
lib/kubectl-ro.in          kubectl-ro wrapper template
lib/bb-pipelines           read-only Bitbucket Pipelines viewer for sessions (GET only)
lib/orca-session.in        Orca worktrees and Claude sessions for a company's own repositories (session-fixes --orca-helper)
                           (create/hooks also copy the main checkout's husky .husky/_ into worktrees)
scripts/kube-readonly-info.sh  print a company's kubectl_readonly block from its kubeconfig
tests/test-kubectl-ro.sh   wrapper tests with a stub kubectl (allowed / refused commands)
tests/test-ops-guard.sh    ops-role guard hook tests (docs/legacy/ops-role.md)
docs/legacy/ops-exec.md           round 18: kubectl exec into cryptospace as an ask (ops role only), exec identity design
lib/kubectl-exec.in        ops-role exec wrapper template (Cryptospace only)
ops/cryptospace/exec-serviceaccount.yaml  exec ServiceAccount, Role, RoleBinding (NOT applied; needs Enrique's yes)
ops/cryptospace/renew-exec-token.sh       short-lived exec token from the admin SSO session (never prints it)
tests/test-kubectl-exec.sh exec wrapper tests with a stub kubectl
tests/test-renew-exec-token.sh renew script tests with stub kubectl and aws
examples/companies.example.json
examples/company-allows.example.json
```
