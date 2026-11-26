# Agent isolation rounds and fixes

Current state as of 2026-11-25 18:00 Europe/Madrid. One entry per round from round 6 on, for the reviewer session and the walls. Sources: the claude-company-isolation CHANGELOG and git history (origin/main 5bd67f9), the Mac apply logs in ~/agent-isolation-session-fixes, and the agent-isolation logs. Template repo: https://github.com/Kavori/claude-company-isolation (private). Mac checkout: /Users/enriqueperez/claude-company-isolation.

## How rounds work

- Each round is a scripts/session-fixes.py run on the Mac's hand-built install under ~/.claude. A dry run is the default. APPLY=1 applies with backups and prints a rollback ts.
- Rollback: `cd ~/agent-isolation-session-fixes && APPLY=1 python3 session-fixes.py rollback <ts>` (R18.2 runs from its own worktree /tmp/cci-r18-2, kept for rollback).
- Rollback order rule: rollbacks restore whole files, so always roll back in reverse apply order, newest first. Current live chain, newest first: R18.3 20261125-184106, then R18.2 20261125-175535, then R18 20261125-173042, then R15 20261124-232152, then R16 20261124-230858, then R14 20261124-222615. Older runs follow in reverse order (R12 guard 20261124-145947, R12 20261124-145105, R11 20261124-143820, R10, R9, R8, R7, R6).
- Narrowed runs use the --no-* flags (--no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate) so only the round's own pieces apply.
- Restart a company session only while it is idle, never during a running turn. Sandbox exceptions load at session start.
- PRs are opened by Personal or the walls. Jarvis merges only on Enrique's explicit yes. Mac applies and cluster changes each need Enrique's own yes.

## Earlier rounds, briefly

- Rounds 1 to 4 (2026-11-23, rollbacks 20261123-181545, -182956, -185008, -190307): merge denies, ci-guard hook, own-repo .git writable with hooks, config and modules locked, per-session company gitconfig, GH_CONFIG_DIR per company, Edit denies on .git internals, preamble gate, company-bin on PATH, ITG session-only gitconfig. Template PR 3, merged 8a72de9.
- Round 5 (2026-11-23 20:50, rollback 20261123-205002): orca-session helper (list, create, open only, own company repos, unsandboxed exact path with an ask) and ci-guard read passes. PR 3.

## Round 6 (2026-11-23)

- What: --gh-actions-logs allows the GitHub Actions log host where github.com is allowed; ci-guard lets reads with pipes, redirects and variable arguments pass, while cancel, delete and non-GET api calls ask.
- Why: gh run view --log failed, and read-only gh/glab calls prompted needlessly.
- PR: 3 (commits 45ed412, ed362bf), merged 8a72de9.
- Mac: applied 21:57, rollback 20261123-215701 (4 changes).
- Known issues: job logs through gh api .../jobs/<id>/logs go to *.blob.core.windows.net, which stays closed.

## Round 7 (2026-11-23)

- What: --worktree-git. Session-only branch.autoSetupMerge=false and push.default=current so git worktree add, prune and new branches work while .git/config stays locked; config.worktree denyWrite only where worktreeConfig is on.
- Why: bring Personal's Crisol workflow in line with Cryptospace (worktree add and prune, upstream branches).
- PR: 3 (commit 7156dff), merged 8a72de9.
- Mac: applied 22:11, rollback 20261123-221150 (5 changes).
- Known issues: branch -u and --track still fail by design; branch-upstream (round 9) is the only writer of upstream config.

## Round 8 (2026-11-23)

- What: .husky deny at repo roots only (--husky-scope), explicit list of secret .env denies instead of wildcards (--env-templates), nested .envrc gets the isolation exports (--nested-envrc), ci-guard treats heredoc bodies as data.
- Why: a global Edit(//**/.husky/**) became a sandbox write deny and broke pnpm/npm installs; wildcard env denies blocked .env.example; nested .envrc shadowed the company one.
- PR: 3 (commit e1cdd86), merged 8a72de9.
- Mac: applied 22:45, rollback 20261123-224541 (14 changes).
- Known issues: re-run after adding a repository in a new place.

## Round 9 (2026-11-23)

- What: crisol-sync and branch-upstream helpers, unsandboxed exact paths with an ask on every run, own company only.
- Why: writes under .claude/skills are a built-in sandbox deny, and .git/config is locked, so Crisol sync and setting an upstream could not run in a session.
- PR: 4 (commit 94a7250), merged 7de6451.
- Mac: applied 23:03, rollback 20261123-230345 (18 changes).
- Known issues: branch-upstream is the only exception to the locked main .git/config.

## Round 10 (2026-11-23/24)

- What: ci-guard asks for a $VAR command word only when it could start CI work; interpreter heredocs that only mention gh/glab as text no longer ask; helpers say to restart a session started before install; --env-templates reports repo .env rules that break lint-staged and expo lint.
- Why: false ci-guard prompts and EPERM from committed repo Read(./.env.*) rules.
- PR: 4 (commit ce8bf89), merged 7de6451.
- Mac: applied 2026-11-23 23:58, rollback 20261123-235844 (19 changes).
- Known issues: repo-side .env rules need cleanup PRs in the repositories, not a template change.

## Round 11 (2026-11-24)

- What: secret-file Read and Edit denies in company settings (--env-reads), pnpm lock folders in /tmp (--pnpm-locks), watchman stub (--watchman-off), Crisol artifact Edit allows (--crisol-artifacts), husky hooks copied into Orca worktrees.
- Why: the env unblock; pnpm, jest and metro failed in sessions; background subagents could not write Crisol artifacts.
- PR: 4 (commits 07639ae, 9a1d7dd), merged 7de6451.
- Mac: applied 14:38, rollback 20261124-143820 (19 changes).
- Known issues: no state.json rule on purpose; .envs/.local was not covered until round 14.

## Round 12 (2026-11-24)

- What: --company-allows moves repository allow lists into the company settings (validated, dangerous rules refused), and --guard-denies adds Bash denies for recursive force rm and git reset --hard.
- Why: committed permissions blocks in repositories were being removed; the guardrails had to live in company settings.
- PR: 6 (commit b182456).
- Mac: applied 14:51, rollback 20261124-145105 (2 changes); guard denies 14:59, rollback 20261124-145947 (5 changes).
- Known issues: Bash prefix denies match only the start of the command text (env, sh -c or a full path get past them).

## Round 13 (2026-11-24)

- What: Write() denies converted to Edit(), ci-guard IndexError fix and map fallback, --scope-guard-globs, --golangci-cache, public env files never glob-matched.
- Why: Write() denies never match in Claude Code; ci-guard crashed without a map; broad plant-file globs broke pnpm install.
- PR: 8, merged b4dd354.
- Mac: NOT applied. The dry run planned 33,020 per-folder Edit rules (8,084 under .bun-cache) and appended an export to all six company .envrc files, so it was stopped and replaced by R17.
- Known issues: see R17.

## Round 14 (2026-11-24)

- What: core-pytest, an unsandboxed Cryptospace-only wrapper that runs only docker compose run --rm -T --no-deps django pytest with allowlisted args; Read and Edit denies on **/.envs/**.
- Why: the KYC session needed backend/core tests without opening the Docker socket (effectively host root) to every sandboxed command.
- PR: 10, merged 6707e26.
- Mac: applied 22:26 narrowed (2 changes), rollback 20261124-222615. KYC session restarted idle.
- Known issues: Read(**/.envs/**) did not match absolute paths; Read(//**/.envs/**) and Edit(//**/.envs/**) added after Enrique's yes (backup bak-envsabs-20261124-223708). From a worktree core-pytest has no database; use core-just pytest.

## Round 15 (2026-11-24): ops role

- What: --ops-role: per company ops-claude (555), ops-guard.py hook, ops.md role file, optional pinned kubectl-ro, and an ops-settings.json overlay. Cryptospace read-only ServiceAccount kube-system/claude-readonly (jobs and cronjobs added 15:27 after Enrique's yes). CINCEL ops has no cloud access.
- Why: a separate supervised ops role with read-only cluster access and a plan Enrique approves first.
- PR: 7, merged e646791.
- Mac: applied for Cryptospace and CINCEL 23:21, rollback 20261124-232152 (11 changes).
- Known issues: ops sessions were blocked by company-guard until R18.2. The read-only token is renewed daily with Enrique's admin SSO login and expires after 24h.

## Round 16 (2026-11-24): core-just

- What: core-just, an unsandboxed Cryptospace wrapper for exact backend/core recipes (manage check, makemigrations --check with --dry-run, schema-v4, schema-v4-check, pytest) on the running core stack, plus core-just capture for Crisol evidence. Env values are redacted.
- Why: KYC Execute blockers needed DB-backed recipes and evidence capture.
- PR: 11, merged cd31cc5.
- Mac: applied for Cryptospace 23:08, rollback 20261124-230858 (2 changes). KYC session restarted idle.
- Known issues: never starts or stops postgres or redis; stops if the core network or postgres container is missing.

## Round 17 (2026-11-24/25): round 13 fix

- What: launcher local export for GOLANGCI_LINT_CACHE instead of .envrc, plant-file rules only at roots and real plant dirs, cap 2000, no broad globs.
- Why: round 13 would have written about 33,000 rules into the Mac user settings and edited every .envrc.
- PR: 13 (head b7caba3), OPEN, not merged.
- Mac: NOT applied. Earlier Mac dry run: 9 changes, 0 .envrc, 294 rules.
- Known issues: merge and apply wait on Enrique. Stray scripts/session-fixes.py.orig on main to clean up.

## Round 18 (2026-11-25): ops kubectl exec as an ask

- What: Cryptospace ops session only. kubectl exec into the cryptospace namespace through the pinned kubectl-exec wrapper is an ask per exact command (permission rule plus ops-guard). Raw kubectl exec, every other write verb, other namespaces and CINCEL stay denied. Normal Cryptospace sessions are denied the wrapper and the exec kubeconfig.
- Why: Enrique, 2026-11-25 17:00: "Well, it should be allowed to use exec under explicit permission but it should be able to do that". First use: wallet_recovery_enabled off for one member (Rocio's request).
- PR: 14, merged b3d6000.
- Mac: applied 17:31, rollback 20261125-173042 (7 changes). RBAC applied: ServiceAccount kube-system/claude-ops-exec with a Role and RoleBinding in cryptospace only. 1-hour tokens minted on demand outside sessions.
- Approval rule: only Enrique answers exec prompts, himself, in the Orca tab. No agent ever answers one, including via orca terminal send (decision file kubectl-exec-approval.md, confirmed 17:35).
- Known issues: the only-Enrique rule is a policy, not technically enforced. The audit line leaves out stdin, so a manage.py shell heredoc is recorded as a shell run, not its content. docs/ops-exec.md status table still says the ServiceAccount is not applied.

## Round 18.1 (2026-11-25): renew can-i subresource fix

- What: renew-exec-token.sh checks create pods --subresource=exec (and attach, portforward, ephemeralcontainers) instead of create pods/exec; AWS config and credential files default to the company env dir.
- Why: kubectl read pods/exec as a pod named exec, answered no, and the script refused to write a token.
- PR: 17, merged 5bd67f9.
- Mac: NOT approved for apply. The live exec token was minted with ~/agent-isolation-session-fixes/renew-exec-token.r18-1.sh.
- Known issues: the installed renew script is still the round 18 version until the apply is approved.

## Round 18.2 (2026-11-25): company-guard ops marker fix

- What: company-guard recognizes ops-claude sessions through an ops marker, so ops sessions are no longer blocked. Generic, so CINCEL ops is fixed too.
- Why: ops sessions from R15 on were blocked by company-guard.
- Branch: fix/r18-2-ops-claude-guard-marker at 88781fb, NOT pushed, no PR.
- Mac: apply approved by Enrique 17:54; applied 17:55:36 CET, rollback 20261125-175535. Mac worktree /tmp/cci-r18-2 kept for rollback.
- Rollback order: R18.2, then R18 20261125-173042, then R15 20261124-232152.
- Known issues: the --settings check is a substring match.

## Round 18.3 (2026-11-25): ops-claude loads only user settings plus the ops settings

- What: ops-claude starts claude with --setting-sources user. The launcher still passes --settings <co>/.claude/ops-settings.json (command-line settings are not a setting source, so they still load), plus --mcp-config and --strict-mcp-config. Applies to every company with an ops-claude (Cryptospace, CINCEL). Wall sessions unchanged.
- Why: ops tabs started in the company folder also loaded the shared cryptospace/.claude/settings.json, whose wall denies on kubectl-exec beat the ops ask ("permission denied, rule from shared project settings"), and settings.local.json, which allows Bash(kubectl:*).
- Branch: local fix/r18-3-ops-claude-setting-sources at 6f7f3c5 (on top of R18.2 88781fb), NOT pushed, no PR. Tests on the box: test-session-fixes 1077 passed, test-guard, fake-home, test-ops-guard, test-kubectl-exec all green.
- Mac: Option A approved by Enrique 18:40 (all 3 changes). Applied 18:41:06 CET, rollback 20261125-184106. Changes: both ops-claude launchers, plus one extra deny in the Cryptospace ops-settings.json, Read(~/.company-env/cryptospace/kubeconfig-exec.expires), because that file appeared when the first exec token was minted after R18. Rerun: 0 changes. Backup of both launchers: ~/agent-isolation-session-fixes/pre-round18-3-backup-20261125-183838.tgz.
- Verify: both installed launch lines read claude --setting-sources user --permission-mode acceptEdits ...; ops-claude --ops-dry-run says ready. In-memory company-guard probe with the new command line: ops Read in own folder passes for Cryptospace and CINCEL, cross-company denied, no CLAUDE_OPS_ROLE or no --settings denied, wall Reads pass.
- Next: Cryptospace opens a fresh ops tab (old tabs 98192 and 99583 keep the old flags). The exec token expired at 18:32 and needs a renewal before any exec.
- Rollback order: R18.3 20261125-184106, then R18.2 20261125-175535, then R18 20261125-173042, then R15 20261124-232152.

## Round 19 and other open items

- R19 orca-status: read-only helper that lists live Orca terminals per company and worktree and marks orphaned ones (session-reuse check, approved by Enrique 17:11). PR 16 (7a40ecd), OPEN.
- Brief template line for every wall ("Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report"): PR 15 (5556704), OPEN.
- PR 12: KHQ 404 docs (a52807b). The 404 came from a board ref instead of the UUID and project cryptospace instead of crypto-space, not the token.
- Review branch review/isolation-allow-vs-deny (805743e): checkpoint 1 inventory in docs/review/allow-vs-deny.md. Reviewer session runs in Orca on Fable at high effort.
- Held: the Auto-review guard on bot shells (only if a wall slips again), a sanctioned push command, the 90-day token and proper role, --orca-runtime-read (stays off).

## Friction log

32 entries so far (per the checkpoint 1 inventory, in docs/review/allow-vs-deny.md). Among them: 9 allow-list misses (3 of them Docker or cloud), 4 deny rules that were too broad, 5 Claude Code built-ins, 4 deliberate locks and 2 guard-hook problems. Entry 31: the sandbox denies shell reads under ~/orca, so git cannot run in an Orca worktree from a session; Personal commits from a Mac shell on Enrique's instruction. Entry 32: round 18.

## Unchanged on purpose

Merge denies (gh pr merge*, glab mr merge*), the aws deny, no state.json deny, --orca-runtime-read off, main .git/config locked (branch-upstream the only writer), no secrets, tokens, kubeconfigs or .env values printed, .envrc and .mcp.json never touched, prod writes only with Enrique's approval.
