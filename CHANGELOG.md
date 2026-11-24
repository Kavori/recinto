# Changelog

Rounds of `scripts/session-fixes.py` (hand-built installs) and the template. Each round is a dry run by
default; `APPLY=1` applies with backups and prints `rollback <ts>`. Restart company sessions after
applying.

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
