# Changelog

Rounds of `scripts/session-fixes.py` (hand-built installs) and the template. Each round is a dry run by
default; `APPLY=1` applies with backups and prints `rollback <ts>`. Restart company sessions after
applying.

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
