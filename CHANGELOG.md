# Changelog

Rounds of `scripts/session-fixes.py` (hand-built installs) and the template. Each round is a dry run by
default; `APPLY=1` applies with backups and prints `rollback <ts>`. Restart company sessions after
applying.

## Round 19 (2026-11-25): read-only orca-status helper (session reuse)

Approved by Enrique 2026-11-25 17:11 Madrid ("Lets do that"), after wall helpers read repos and ran
kubectl-ro from their own shell when an Orca tab was orphaned. Independent of rounds 17 and 18.

- **`--orca-status`:** installs `lib/orca-status.in` as `~/.claude/company-bin/<co>/orca-status`
  (mode 555) per company. It lists the company's Orca terminals per worktree as live, busy,
  no-claude, orphaned, disconnected, mismatch or unknown, and says which tab to reuse, or prints
  the `orca terminal create ... --command 'claude --continue'` line for a new tab in the same
  worktree. `--worktree`, `--under` (sub-walls such as kavori/easy-meat), `--all`, `--json`.
- **Read only.** Only `orca terminal list`, `orca agent list` and `orca worktree list` (other verbs
  refused in code), `~/.claude/sessions/*.json` and `ps -o pid=,comm= -p`. No kill, close, send or
  write. No previews, titles, session ids, tokens or env values in the output; Orca errors are
  suppressed. Uncertain process state gives `verify` (stop and report), never a new session.
- Settings: same shape as orca-session (excludedCommands for the exact path, ask rules for the
  path and the bare name, company-bin denyWrite + Edit deny). See docs/orca-status.md.

- Tests: `tests/test-orca-status.sh` 98 (new); `tests/test-session-fixes.sh` 1059 unchanged (after round 18).

## Round 18 (2026-11-25): kubectl exec in the Cryptospace ops role, as an ask

Enrique, 2026-11-25 17:00 Madrid (Cryptospace chat, via Jarvis): "Well, it should be allowed to use
exec under explicit permission but it should be able to do that". First use: one prod flag change
for one member (`wallet_recovery_enabled` off, Rocio's request). Details: docs/ops-exec.md.

- **`exec` block in `--ops-config` (Cryptospace only):** `{"kubeconfig": "kubeconfig-exec",
  "context": "cryptospace-exec", "namespace": "cryptospace"}`. Refused for any other company or
  namespace, for the full or read-only kubeconfig, for the read-only context and with extra keys.
- **`lib/kubectl-exec.in` -> `~/.claude/company-bin/cryptospace/ops/kubectl-exec` (555):** pinned
  exec kubeconfig, context, namespace and kubectl binary; `-n cryptospace` required; only `-c`, `-i`,
  one `deploy/NAME` or pod target, `--` and a command; runs kubectl under `env -i`; fails closed
  without the exec kubeconfig or after the recorded expiry; audit line per call (no stdin).
  `ops/exec.json` (444) tells the guard the namespace and wrapper path.
- **ops-guard:** `--exec-config` turns the one accepted shape (the wrapper's absolute path as the
  whole command, at most one quoted heredoc as stdin) into a hook `ask`; every other form that names
  kubectl-exec is refused, raw `kubectl exec` stays refused with a hint, and a flag before the kubectl
  verb that could hide it (`kubectl -v get exec ...`) is refused for every company. Internal errors
  now deny. Without `--exec-config` (CINCEL, or before the round) every exec is refused as before.
- **Settings:** Cryptospace ops settings get the ask rule and `sandbox.excludedCommands` for the
  wrapper's exact path, Read/Edit denies for the exec kubeconfig, and Edit deny + denyWrite for
  `~/.claude/ops-audit`. The normal Cryptospace settings get Bash denies for the wrapper and Read/Edit
  denies + denyRead for the exec kubeconfig. Allow lists and all other denies are unchanged.
- **ops.md:** an exec section for Cryptospace only; CINCEL's role file is byte-identical to round 15.
  ops-claude and kubectl-ro are unchanged.
- **NOT applied:** `ops/cryptospace/exec-serviceaccount.yaml` (ServiceAccount
  `kube-system/claude-ops-exec`, Role + RoleBinding in `cryptospace`) and
  `ops/cryptospace/renew-exec-token.sh` (1h bound tokens from the admin SSO session, can-i checked,
  never printed). Creating the ServiceAccount is a cluster change that needs Enrique's own yes.

- Tests: `tests/test-ops-guard.sh` 479 (was 112: round 15 corpus in three passes incl. CINCEL, exec
  ask and bypass cases), `tests/test-kubectl-exec.sh` 51 (new), `tests/test-renew-exec-token.sh` 20
  (new), `tests/test-session-fixes.sh` 1059 (was 985).

## Round 16 (2026-11-24)

Cryptospace backend/core DB-backed `just` recipes and Crisol evidence capture, for the KYC
Execute blockers (B-1, B-2), through one more narrow unsandboxed wrapper. Independent of round
15 (ops role); in a run with both flags the company settings get the core-just rules first, so the
ops overlay copies them.

- **`--cryptospace-core-just`:** installs `lib/core-just.in` as
  `~/.claude/company-bin/cryptospace/core-just` (mode 555). Exact commands only:
  `manage check`, `manage makemigrations --check`, `schema-v4`, `schema-v4-check`, `pytest
  [allowlisted args]` (full suite with no args). Each is one `docker compose
  --project-directory <checkout> -f <generated compose> run --rm -T --no-deps django <recipe>`,
  translated from backend/core's justfile. `makemigrations --check` also gets `--dry-run` so
  it never writes migration files. `schema-v4-check` runs schema-v4, then compares
  `docs/api/v4/openapi.yaml` with the index in Python (`git cat-file`, no diff drivers or
  filters) instead of `git diff --exit-code`. No docker or compose flags are accepted.
- **Reuses the running core stack.** The generated compose turns `cardholder_network` into the
  external network `--core-network` (default `core_cardholder_network`), so the one-off django
  container reaches the core stack's `postgres` and `redis` by their service names. Before every
  run it checks that the network exists and that `--core-postgres` (default
  `cardholder_local_postgres`) is running, and stops otherwise. It never starts, stops or
  recreates postgres or redis. core-pytest (round 14) is unchanged: from a worktree its compose
  project is the worktree name, so it has no database; use `core-just pytest` for DB tests.
- **`core-just capture KIND ID [--feature SLUG] [--pairs-with T] [--expect-fail|--expect-pass]
  -- CMD`:** writes Crisol evidence exactly where crisol-capture does
  (`docs/ai/features/<slug>/evidence/<kind>/<id>.txt`, `evidence/raw/<kind>-<id>.txt`, one row in
  `evidence/captures.jsonl`) with the crisol header keys plus `branch`, `head` and `captured_by`.
  KIND is red, green, verify (= gate), gate or suite. The feature folder must already exist. Writes
  never follow symlinks and replace files instead of writing through links. It does not run the
  repository's crisol-capture (that would run session-editable code outside the sandbox) and does
  not tick tasks.md.
- **Env values never reach the output.** Values from the main checkout's `.envs/.local` files and
  `user:password@` in URLs are replaced with `[redacted]` on the terminal and in captures. Env files
  stay in the main checkout (absolute `env_file` paths in a 0700 cache compose per checkout).
- Settings (Cryptospace only): `sandbox.excludedCommands` for the exact path (and `path *`), ask
  rules for the path and the bare name, denyWrite + Edit deny for `~/.claude/company-bin`, and
  Read/Edit denies for `**/.envs/**` and `//**/.envs/**`. Independent of every other flag: run it
  alone with the `--no-*` flags and nothing from round 13 is applied. Restart the Cryptospace
  session after applying.

- Tests: `tests/test-core-just.sh` 80, `tests/test-session-fixes.sh` 985 (was 947 after round 15).

## Round 15 (2026-11-24): ops role (session-fixes --ops-role)

* `--ops-role --ops-config FILE`: per company, `ops-claude` (555), `ops/ops-guard.py`, `ops/ops.md`,
  optional pinned `kubectl-ro`, and `<company>/.claude/ops-settings.json` (444). See docs/ops-role.md.
* `lib/ops-guard.py`: PreToolUse hook for ops sessions; `tests/test-ops-guard.sh` (112 checks).
* Overlay file rules are Read/Edit only (no Write rules, which never match).
* Config pointers are validated: no full kubeconfig, no admin AWS role, file names only.
* `ops/cryptospace/`: the read-only ServiceAccount `kube-system/claude-readonly` (ClusterRole rule
  set + RoleBindings in the three app namespaces), applied 2026-11-24 15:15 Madrid after Enrique's
  yes, with the kubeconfig, renewal and rollback steps. `ops/ops-config.json`: Cryptospace (kube
  pointer) and CINCEL (no cloud access).

## Round 14 (2026-11-24)

Cryptospace-only compose pytest helper, so a session can run backend/core tests without opening
the Docker socket to every sandboxed command.

- **`--cryptospace-core-pytest`:** installs `lib/core-pytest.in` as
  `~/.claude/company-bin/cryptospace/core-pytest` (mode 555). It runs only
  `docker compose --project-directory <core checkout or worktree> -f <generated compose>
  run --rm -T --no-deps django pytest` plus allowlisted pytest args (paths, `-k`/`-m`,
  `--reuse-db`, and a short list of other pytest flags). Docker and compose flags are
  refused. The company settings get `sandbox.excludedCommands` for that exact absolute path
  (and `path *`), ask rules for the path and the bare name, denyWrite + Edit deny for
  `~/.claude/company-bin`, and Read/Edit denies for `**/.envs/**`. Other companies are
  left alone.
- **A Docker socket is effectively host-root** (a container can mount the host filesystem).
  This is narrower than `sandbox.network.allowUnixSockets` for `/var/run/docker.sock` (or
  `allowAllUnixSockets`, which must not be used) and narrower than excluding `docker *` or
  `just *` from the sandbox. Those options would let a session run arbitrary `docker run -v`.
- **`.envs/.local` is not copied into Orca worktrees.** cookiecutter-django local env lives
  in the main checkout's gitignored `.envs/.local/` (`.django`, `.postgres`, `.web3`). The
  helper points compose at those files via absolute `env_file` paths in a generated compose
  file under `~/.cache/company-isolation/cryptospace/core-pytest/` (0700). It never prints
  their values. If `.django` or `.postgres` are missing, it tells you to create them in the
  main checkout outside the session. Current `--env-reads` name lists do not cover
  `.envs/.local/*`; the new `**/.envs/**` denies close that gap for Cryptospace.
- Restart the Cryptospace Claude session after applying (sandbox exceptions load at start).

- Tests: `tests/test-core-pytest.sh` 31, `tests/test-session-fixes.sh` 873 (was 854).

## Round 13 (2026-11-24)

Write() path denies, ci-guard crash, pnpm EPERM from broad plant-file globs, golangci-lint cache, and public env files.

- **Write(path) denies never match.** Official Claude Code docs: use `Edit(path)`; Edit covers Write and the other file-writing tools. The template already emitted Edit. `unwrite()` still converts leftover Write() rules in user and company settings and drops a converted rule when that Edit() is already present. Remaining "Deny rule Write(./.env) never matches" warnings come from committed repository `.claude/settings.json` until the cleanup PRs merge.
- **ci-guard IndexError.** A missing company-map argument no longer crashes the hook (`hook error (IndexError)`). The map is loaded from argv[1], then `COMPANY_ISOLATION_MAP`, then `~/.claude/company-map.json` and `~/.config/company-isolation/company-map.json`. A missing map asks with "company map path missing". `gh workflow run deploy.yml` asks with the proper ci-guard reason. `sh -c` is no longer a blanket ask just because the script contains `$`: `sh -c 'gh pr list -R $REPO'` does not prompt; `sh -c "$CMD"` and scripts that start CI work still do. A `$VAR` in command position that cannot start CI (`$B/crisol-tasks ...`) and a python3 heredoc that only mentions gh/glab in data do not prompt.
- **`--scope-guard-globs`:** replace `Edit(//**/.claude/settings*.json)` and `Edit(//**/.envrc)` in the user (and company) settings with per-folder rules at company folders, checkouts and worktrees, skipping `node_modules`, the pnpm store and tmp. Those broad rules became sandbox write denies and made `pnpm install` fail with `ERR_PNPM_EPERM` when a package shipped `.claude/settings.local.json`. Claude Code's built-in protected paths for `.idea/` and `.vscode/` (also under `node_modules`) cannot be overridden; install those packages outside the session.
- **`--golangci-cache`:** each company session gets `GOLANGCI_LINT_CACHE=$HOME/.cache/company-isolation/<co>/golangci-lint`, the folder is created 0700, it is on the company's sandbox `allowWrite`, and the company `.envrc` exports it. `lib/generate.py` writes the same path (and `install.sh` creates it via `cli_dirs`). This avoids `~/Library/Caches/golangci-lint`, which the sandbox cannot write.
- **Public env files.** Company denies never glob-match `*.example`, `.env.development` or `.env.production`. `--env-templates` no longer adds `Edit(**/.env.development)` / `Edit(**/.env.production)`. Leftover `Read(**/.env.*)` (and the same with Edit/Write, or `//**/`) is stripped. Untracked `.env.production` can still get a per-path deny from `--env-reads`. `.env.example` EPERM in `git status` is primarily a committed repository `Read(./.env.*)`, which the open cleanup PRs remove.

- Tests: `tests/test-session-fixes.sh` 854 (was 704), `tests/fake-home.sh` 90 (was 81).

## Round 12 (2026-11-24)

Repository allow lists move into the company settings: `--company-allows FILE`
(`examples/company-allows.example.json`). This goes with removing the committed `permissions` blocks from
the repositories.

- FILE maps company, then source repository, to rules. Each rule is checked before anything is
  written. Accepted: `Bash(<command>)` with a fixed command word, `mcp__<server>__<tool>` without
  wildcards, and bare `Read`/`Glob`/`Grep`. Refused, and the run stops: Edit/Write/WebFetch, `Bash(*)`,
  shell operators, `rm`, `sudo`, shells, `curl`/`ssh`, cloud and cluster tools, `git push/reset/clean/config`,
  `gh pr merge`, `glab mr merge`, `gh auth`, `docker run/exec`, and word prefixes of those (`git *`).
- Bare `Read`/`Glob`/`Grep` become `Read(//<folder>/**)` for the company's own folders. A folder that
  holds a nested company (for example kavori/cryptospace) is left out, so the rule never reaches
  another company.
- Deny and ask rules are not touched and still win. The report names every allow that an ask or
  deny shadows (for example `docker compose` under an ask on `docker`).
- Rules are only added. To take one back, delete it from the company settings or run `rollback <ts>`.
- **Guard denies** (`--guard-denies`, `--guard-skip CO`): company Bash denies that bring back the
  guardrails from the repos' removed `permissions` blocks: recursive force `rm` (`rm -rf*`, `-fr`, `-Rf`,
  `-fR`, `-r -f`, `-f -r`, `-R -f`, `-f -R`, `--recursive --force`, `--force --recursive`, `-r --force`,
  `--recursive -f`) and `git reset --hard*`. Only deny rules are added. Plain `rm file`, `rm -r dir`
  and `git reset --soft` are not affected.

## Round 11 (2026-11-24)

Env unblock, template side. New flags: `--env-reads`, `--pnpm-locks`, `--watchman-off`,
`--crisol-artifacts`; orca-session (installed with `--orca-helper`) gains husky support.

- **Secret files in the company settings** (`--env-reads`, also `lib/generate.py`): Read and Edit
  denies for `.env`, `.env.local`, `.env.*.local`, `.dev.vars` (the kavori-uptime gap),
  `.dev.vars.local`, `.env.keys`, `firebase-adminsdk-*.json`, `serviceAccount*.json`, `AuthKey_*.p8`,
  plus per-path denies for untracked `.env.<x>`, `.dev.vars.<x>` and `local.yaml/yml` found in each
  checkout and worktree. Tracked env files stay readable. Repositories' `permissions` blocks are listed
  with the proposed removal; repositories are not edited.
- **pnpm locks** (`--pnpm-locks`): user `allowWrite` for the four pnpm lock folders in `/tmp`
  (`pnpm-store-operation-locks-<uid>`, `pnpm-dir-locks-<uid>`, `pnpm-modules-swaps-<uid>`,
  `pnpm-verify-deps-install-locks-<uid>`), nothing else in `/tmp`.
- **watchman** (`--watchman-off`): stub on the session PATH; jest/metro crawl without watchman. The
  watchman state folder stays closed (its daemon runs outside the sandbox).
- **Crisol artifacts** (`--crisol-artifacts`): Edit allows for `docs/ai/features|records|debt/**` and
  `docs/ai/lessons-index.md`, for background subagents. No state.json rule.
- **husky in worktrees**: `orca-session create` copies the main checkout's generated `.husky/_` into
  the new worktree; `orca-session hooks WORKTREE` for existing ones. `.git/config` stays locked.
- Tests: `tests/test-session-fixes.sh` 704 (was 631), `tests/fake-home.sh` 81 (was 79).

Unchanged on purpose: merge denies (`gh pr merge*`, `glab mr merge*`), the aws deny, no state.json
deny, `--orca-runtime-read` off, KHQ token and context, main `.git/config` locked (branch-upstream
is the only writer).

## Rounds 1 to 10

See the numbered list at the top of `scripts/session-fixes.py` and docs/git-in-sessions.md.
