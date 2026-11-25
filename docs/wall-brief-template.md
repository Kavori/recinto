# Wall brief template

Shared opening for every brief a wall bot writes: briefs for its own helpers (background agents,
subagents) and briefs it hands to Orca sessions (`orca worktree create --prompt`, `orca agent
launch --prompt`, `orca-session create|open --brief`, orchestration `dispatch` mail).

Approved by Enrique on 2026-11-25 at 17:11 (Madrid). On that day wall helpers read repositories
and ran `kubectl-ro` from their own shell when their Orca tab was orphaned. The full rule is in
personal-memory at `projects/agent-isolation/decisions/orca-only-way-of-work.md`.

## The required line

Every brief starts with this exact line:

```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
```

What it means:

- **Orca only.** Repository reads, code changes, test runs and cluster reads (`kubectl-ro`, ops
  tabs) happen inside the wall's Orca tab for that worktree, under the company wrapper and its
  sandbox. A helper never clones, greps, reads or runs them from its own shell.
- **No live tab: open one.** Reuse the live tab for the task. If it is gone or orphaned, open a
  new tab in the same worktree with `claude --continue`
  (`orca terminal create --worktree path:<abs> --title <role> --command 'claude --continue' --json`),
  never a fresh session that leaves the old one stale. Unused tabs are closed by the nightly
  cleanup once their work is pushed.
- **Blocked: stop and report.** If Orca, the sandbox or a permission blocks the task, the helper
  stops and reports the exact block to the wall. It does not fall back to direct reads, another
  tool, or a lower-level route.

## Brief skeleton

```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report

Wall: <wall>. Worktree: <abs path>. Tab: <term_... to reuse, or "open one with claude --continue">.
Task: <outcome>. Card: KHQ-<key> <url>.
Done when: <acceptance criteria>.
Never: merge, push to main, touch prod, print secrets. Leave the PR/MR ready for Jarvis.
```

## Ready-to-paste snippets per wall

Each wall pastes its block at the top of its own brief templates (its skill, routine or memory
note that builds briefs). The first line is the same for every wall; the second names the
wall's own folder so a helper can tell its tabs apart.

**Kavori**
```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
Wall: Kavori (~/Documents/projects.nosync/kavori, not cryptospace/ or easy-meat/). Work only in Kavori's Orca tabs.
```

**Cryptospace**
```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
Wall: Cryptospace (~/Documents/projects.nosync/kavori/cryptospace). Cluster reads only through kubectl-ro or the ops tab, inside Orca.
```

**EasyMeat**
```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
Wall: EasyMeat (~/Documents/projects.nosync/kavori/easy-meat). Work only in EasyMeat's Orca tabs.
```

**Cincel**
```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
Wall: Cincel (~/Documents/projects.nosync/cincel). Work only in Cincel's Orca tabs.
```

**ITG**
```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
Wall: ITG (~/Documents/projects.nosync/itg). Work only in ITG's Orca tabs.
```

**Termoapp**
```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
Wall: Termoapp (~/Documents/projects.nosync/personal/termoapp). Work only in Termoapp's Orca tabs.
```

**Personal**
```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
Wall: Personal (~/Documents/projects.nosync/personal, not termoapp/). Work only in Personal's Orca tabs.
```

## Finding the tab to reuse

Once session-fixes round 19 (`orca-status`, read only) is applied, a wall can ask which tab to
reuse before it writes the `Tab:` line: `~/.claude/company-bin/<co>/orca-status --worktree <abs>`
(see docs/orca-status.md on that branch). Until then use `orca terminal list --json` and
`orca agent list --json` from the wall's shell, which only list Orca's own state.
