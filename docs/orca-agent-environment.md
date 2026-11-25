# Orca agent environment

Short rules for wall sessions. Flags are from Orca 1.4.272 on the Mac (1.4.273 does not change send or `--from`). The full current-state decision is in personal-memory at `projects/jarvis/decisions/orca-agent-environment.md`. The env-unblock work and the ops role implementation are not approved yet; do not apply them from this page.

## Briefs

Every brief a wall writes, for its own helpers or for an Orca session, starts with this exact line (approved 2026-11-25 17:11 Madrid; template and per-wall snippets in [wall-brief-template.md](wall-brief-template.md)):

```text
Orca only, no direct repo or cluster reads from your own shell; if no live tab, open one; if blocked, stop and report
```

## Roles and worktrees

Coder, ops, and investigation each get their own role tab, with their own wrapper and credentials where needed. One Orca worktree per line of work. Open a role tab in that worktree with:

```text
orca terminal create --worktree path:<abs> --title <role> --command <wrapper> --json
```

Keep tabs as terminals, not chat tabs. `orca-session` inside a session is still `list`, `create`, and `open` only. Out-of-session walls and Jarvis may call `terminal create` directly.

Ops runs Claude Code in auto-edit mode, with a command allowlist and a role `.md`. Its mission comes from the requesting agent's initial prompt. It must state its plan and get Enrique's approval before it acts.

## Mail

Agents talk with orchestration mail, not by typing into another agent's terminal.

- Send: `orca orchestration send --to term_<uuid> --subject "..." --body "..." --type question --json`
- Chat tabs: `--to orca_session_id:<id>`. A terminal agent's session id is refused for sending.
- Types: `question`, `dispatch`, `merge_ready`, `handoff`. Omitted `--type` is `status`.
- Receive with `orca orchestration check`. Reply with `orca orchestration reply --id <message_id> --body "..." --json`.

Put a one-line KHQ audit note on the card for every cross-agent message. Never use `orca terminal send` to message an agent.

### Sending from outside a tab

`orca orchestration send` from a plain shell (no live Orca tab) fails with `no_active_sender_terminal`:

> Could not determine the sender terminal for this orchestration command. Pass --from <terminal-handle> or run the command inside a live Orca terminal with ORCA_TERMINAL_HANDLE set.

Usage includes `--from <handle>`. If `--from` is omitted, the CLI uses `ORCA_TERMINAL_HANDLE`, then the implicit active terminal. Empty `--from` is `invalid_argument`. An explicit `--from` is accepted at parse time without a liveness check, including a fabricated handle, so do not invent one. `bot:<name>` is a `--to` recipient, not a `--from` sender. `ORCA_PANE_KEY` remints a stale env handle only inside a live pane.

Pattern: keep one long-lived coordinator terminal per company, confirm it is live with `orca terminal show --terminal term_<uuid>`, and have walls pass that real handle with `--from`. Prefer `--from` over a possibly stale `ORCA_TERMINAL_HANDLE`. These flags are from Orca 1.4.272 on the Mac; 1.4.273 does not change send or `--from`.

## Unblocking, lifecycle, and workarounds

A wall bot or Jarvis unblocks a stuck agent from outside the session. If the CLI cannot, flag Enrique.

- Detect: `orca agent list --state waiting` or `--state blocked`, `orca worktree ps --agent-wait`, and `orca terminal show --terminal term_<uuid>`.
- Read: `orca terminal read --terminal term_<uuid> --screen --json`.
- Answer a permission prompt with two separate calls: `orca terminal send --terminal term_<uuid> --text y`, then `orca terminal send --terminal term_<uuid> --enter`. Combined `--text` and `--enter` is refused with `agent_prompt_blocked`.
- Supervised worker prompts can be refused with `orca orchestration deny`.
- Close then `terminal create` only as a last resort, and only one pane or tab. Never `orca terminal close --worktree ... --all`.

Sessions stay open and only close when it matters. Orca has no resume command, so memory carries continuity across a fresh session.

If a session is blocked and the official path cannot be used yet: log the block, work around it outside the session, never touch secrets, production writes, or merges, and bring anything critical or sensitive to Enrique.

## Skills

Use `orca-cli` and `orchestration` (`orca skills get orca-cli`, `orca skills get orchestration`). Use `orca-computer-use` only as a fallback when a prompt cannot be answered through the terminal.
