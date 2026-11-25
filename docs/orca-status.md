# orca-status: which Orca tab to reuse (round 19, read only)

Approved by Enrique on 2026-11-25 at 17:11 (Madrid), after wall helpers worked from their own
shell instead of an Orca tab. The rule this helper supports:

1. **Reuse the live tab for the task.** One worktree, one Claude tab for a line of work.
2. **If the tab is gone or orphaned, start a new tab with `claude --continue` in the same
   worktree**, so the new tab picks up the last conversation there:
   `orca terminal create --worktree path:<abs> --title <role> --command 'claude --continue' --json`
3. **Never open a fresh session that leaves the old one stale.** A busy tab gets orchestration
   mail (or you wait); a waiting or blocked tab gets unblocked (docs/orca-agent-environment.md).
4. **Unused tabs are closed by the nightly cleanup** (`orca-wall-cleanup.sh`) once their work is
   pushed. Walls never close tabs themselves.

## Usage

```text
~/.claude/company-bin/<co>/orca-status [--worktree PATH] [--under PATH] [--all] [--json]
```

| Wall | Command |
|---|---|
| Kavori | `~/.claude/company-bin/kavori/orca-status` |
| Cryptospace | `~/.claude/company-bin/cryptospace/orca-status` |
| EasyMeat | `~/.claude/company-bin/kavori/orca-status --under ~/Documents/projects.nosync/kavori/easy-meat` |
| Cincel | `~/.claude/company-bin/cincel/orca-status` |
| ITG | `~/.claude/company-bin/itg/orca-status` |
| Termoapp | `~/.claude/company-bin/personal/orca-status --under ~/Documents/projects.nosync/personal/termoapp` |
| Personal | `~/.claude/company-bin/personal/orca-status` |

`--worktree PATH` answers "which tab do I use for this task". `--json` gives the same data for
scripts (`action` is `reuse`, `busy`, `new` or `verify`, with `reuse` holding the handle).

Example:

```text
~/orca/workspaces/core/kyc-fix  [feat/kyc-fix]
  live         term_1a2b...  Claude tab  (Claude is done)
  orphaned     term_9f8e...  Claude tab  (Orca marks the terminal orphaned)
  -> reuse term_1a2b... (Claude tab, Claude done)
~/orca/workspaces/core/old-spike  [spike]
  orphaned     term_77aa...  Claude tab  (Orca marks the terminal orphaned)
  -> no live Claude tab: open one that continues the last session here: orca terminal create --worktree path:/Users/.../old-spike --title <role> --command 'claude --continue' --json
read only: nothing was closed, sent or changed
```

## Status per terminal

| Status | Meaning |
|---|---|
| `live` | connected, not orphaned, a Claude process runs in the worktree and Orca shows a Claude agent on this pane; worktree and branch match Orca's worktree list |
| `busy` | live, and Claude is working right now: mail it, do not type into it |
| `no-claude` | the tab is alive but no Claude runs there (plain shell, Claude exited, or the process is not linked to this pane) |
| `orphaned` | Orca marks the terminal orphaned (its pane is gone) |
| `disconnected` | Orca reports the terminal as not connected |
| `mismatch` | the worktree is gone from Orca or from disk, the tab's branch differs from the worktree's branch, or its Claude agent belongs to another worktree |
| `unknown` | Claude processes could not be checked (`ps` failed, no `~/.claude/sessions`), or another agent kind owns the pane |

Per worktree the advice is: `reuse` the newest live tab (other live Claude tabs are left for the
nightly cleanup), `busy` (mail it or wait), `new` (the `claude --continue` command above), or
`verify` when process ownership is uncertain: then stop and report, and do not open a duplicate.

## How it finds things (same sources as orca-wall-cleanup)

- `orca terminal list --json`: handle, worktree path, branch, `orphaned`, `connected`, tab and leaf ids.
- `orca agent list --json`: Claude agents by `paneKey` (`<tabId>:<leafId>`), their state and worktree.
- `orca worktree list --limit=500 --json`: the worktrees Orca knows, with their branch.
- `~/.claude/sessions/<pid>.json` (`cwd`) plus `ps -o pid=,comm= -p <pids>`: which Claude processes are alive.
- Ownership: a terminal belongs to the company when its worktree folder, or the main checkout its
  `.git` file points to (Orca's `~/orca/workspaces/...` folders), is inside the company's roots from
  the company map. Nested companies are left out; terminals without a worktree are skipped.

## Read-only guarantees

- The only Orca calls are `terminal list`, `agent list` and `worktree list`; any other verb is
  refused in code. The CLI gets a clean environment (HOME, USER, LOGNAME, PATH, LANG only).
- It never kills, closes, sends, renames, writes or deletes anything, and never opens the Orca
  runtime file itself (it only checks that it is readable, to tell a sandboxed run apart).
- It never prints terminal previews, agent messages, terminal or agent titles, session ids,
  tokens or environment values. Orca errors are reported as "details suppressed". Control
  characters from Orca data are replaced.
- Session checks: a session with another `CLAUDE_COMPANY` is refused; inside Claude Code
  (`CLAUDECODE` set) it must be this company's session. Walls run it from their own Mac shell.

## Install (session-fixes round 19)

`--orca-status` installs `lib/orca-status.in` as `~/.claude/company-bin/<co>/orca-status` (555)
per company and gives each company's settings the same rules as orca-session:
`sandbox.excludedCommands` for the exact path (and `path *`), ask rules for the path and the bare
name, `denyWrite` + `Edit` deny for `~/.claude/company-bin`. No allow rule, nothing opened in the
Orca folder. It is independent of every other round, so run it alone with the `--no-*` flags.

## Mac plan (not run; needs Enrique's yes through Jarvis after the PR merges)

Run as one approved Mac shell call per step, while no company session is mid-turn for step 3.

1. **Stage** the merged files next to the script the earlier rounds use:
   ```sh
   cd ~/agent-isolation-session-fixes && cp session-fixes.py session-fixes.py.pre-r19
   # copy scripts/session-fixes.py and lib/orca-status.in from merged main into this folder
   ```
2. **Dry run** (writes nothing; check the `[orca-status helper, read only]` section and that the
   change count is only the five helpers plus five company settings files):
   ```sh
   NO=(--no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate)
   python3 session-fixes.py "${NO[@]}" --company kavori --company cryptospace --company cincel \
     --company itg --company personal --orca-status
   ```
3. **Apply** (prints `rollback <ts>`; record it):
   ```sh
   APPLY=1 python3 session-fixes.py "${NO[@]}" --company kavori --company cryptospace --company cincel \
     --company itg --company personal --orca-status
   ```
4. **Smoke test, read only**, from a plain Mac shell:
   `~/.claude/company-bin/cryptospace/orca-status` and `... --json | jq '.read_only'` (expect `true`).
   Compare with `orca terminal list --json | jq '[.result.terminals[]|select(.orphaned)]|length'`.
5. **Walls' Mac approval**: walls run the helper from their own Mac shell, so the saved
   Mac command rule (today only `orca-wall-cleanup.sh`) needs one more entry per wall for its
   exact `orca-status` path. That is Enrique's own approval card; nothing here adds it.
6. **Sessions** pick up the new excludedCommands rule only when they start. Restart company
   sessions only while idle, never mid-turn. Until then walls can still use the helper.

**Rollback:** `APPLY=1 python3 session-fixes.py rollback <ts>` removes the five helpers and
restores the five settings files. If round 18 or another round is applied after round 19,
roll back in reverse order (rollbacks restore whole files). Restore the previous script with
`mv session-fixes.py.pre-r19 session-fixes.py`.

Tests: `tests/test-orca-status.sh` (fake Orca CLI, fake `ps`, fake `~/.claude/sessions` in a
throwaway HOME).
