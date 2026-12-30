#!/bin/bash
# Runs inside the environment. Prepares Claude Code for the repositories on the data disk, so a new
# session starts with no question. It marks each main checkout as trusted, which covers all its
# worktrees. It also rejects the MCP servers that the repositories declare in .mcp.json: the
# environment uses only the servers in /etc/claude-code/managed-mcp.json. No secrets.
# A repository of the definition that has no checkout is not in the list, and it stops nothing.
# Safe to run again. Run it after each clone of a new repository.
set -euo pipefail
# RECINTO_DATA_DISK names another folder, for a test without a VM.
D="${RECINTO_DATA_DISK:-$(ls -d /mnt/lima-*-data | head -1)}"
STATE="$HOME/.claude.json"
[ -f "$STATE" ] || { echo '{}' > "$STATE"; chmod 600 "$STATE"; }
# A main checkout has a .git directory. A worktree has a .git file, so it is not listed.
REPOS=$(find "$D/code" -path "$D/code/worktrees" -prune -o -maxdepth 4 -type d -name .git -print | sed 's#/\.git$##' | sort)
[ -n "$REPOS" ] || { echo "No repository found in $D/code."; exit 1; }
if pgrep -x claude >/dev/null; then echo "Warning: a Claude Code session runs. It can overwrite this change. Run again after it stops."; fi
TMP=$(mktemp "$STATE.XXXXXX")
printf '%s\n' "$REPOS" | jq -R . | jq -s . \
  | jq --slurpfile s "$STATE" '. as $r | $s[0] | reduce $r[] as $p (.; .projects[$p] = ((.projects[$p] // {}) + {hasTrustDialogAccepted: true}))' > "$TMP"
chmod 600 "$TMP"
mv "$TMP" "$STATE"
echo "Trusted main checkouts: $(printf '%s\n' "$REPOS" | wc -l | tr -d ' ')"
printf '%s\n' "$REPOS" | sed "s#^$D/code/#  #"

# Claude Code asks about each server of a .mcp.json by name, so the names go in the user settings.
SETTINGS="$HOME/.claude/settings.json"
mkdir -p "$HOME/.claude"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
NAMES=$(for r in $REPOS; do if [ -f "$r/.mcp.json" ]; then jq -r '(.mcpServers // {}) | keys[]' "$r/.mcp.json" 2>/dev/null || true; fi; done | sort -u)
TMP=$(mktemp "$SETTINGS.XXXXXX")
printf '%s\n' "$NAMES" | jq -R 'select(length > 0)' | jq -s . \
  | jq --slurpfile s "$SETTINGS" '. as $n | $s[0] | .disabledMcpjsonServers = (((.disabledMcpjsonServers // []) + $n) | unique)' > "$TMP"
mv "$TMP" "$SETTINGS"
echo "Rejected project MCP servers: $(jq -r '.disabledMcpjsonServers | join(", ")' "$SETTINGS")"
