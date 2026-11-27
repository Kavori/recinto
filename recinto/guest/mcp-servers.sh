#!/bin/bash
# Runs inside the environment. Writes the MCP servers of the company to the managed file of Claude
# Code. Only the servers of that file load. It reads the list that the bootstrap copies from the
# definition to ~/.config/recinto/mcp: one line for each server, with the name, the URL and the
# credential name. The file holds no token: Claude Code gets the header from mcp-headers.sh at each
# connection. With an empty list it creates an empty file when none exists, and never changes a
# file that exists. "mcp-servers.sh render" prints the JSON and changes nothing. Safe to run again.
set -euo pipefail
LIST="$HOME/.config/recinto/mcp"
# RECINTO_MCP_FILE names another file, for a test without a VM.
OUT="${RECINTO_MCP_FILE:-/etc/claude-code/managed-mcp.json}"
HELPER="$HOME/.local/share/recinto/guest/mcp-headers.sh"

die() { echo "mcp-servers.sh: $*" >&2; exit 1; }

# Claude Code runs the helper command in a shell, so the path and the credential name must be safe.
[[ "$HELPER" =~ ^[A-Za-z0-9._/-]+$ ]] || die "the path of mcp-headers.sh has a character that is not allowed"
# The list is absent on an environment that an older bootstrap provisioned.
[ -f "$LIST" ] || LIST=/dev/null
NEW=$(jq -Rn --arg helper "$HELPER" '
  [inputs | select(length > 0) | split("\t")
    | if length != 3 or (.[2] | test("^[A-Za-z0-9._-]+$") | not) then error("a line is not valid") else . end
    | {key: .[0], value: {type: "http", url: .[1], headersHelper: ($helper + " " + .[2])}}]
  | {mcpServers: from_entries}' "$LIST") || die "cannot read the list in $LIST"
if [ "${1:-}" = render ]; then printf '%s\n' "$NEW"; exit 0; fi

NAMES=$(jq -r '.mcpServers | keys_unsorted | join(", ")' <<<"$NEW")
sudo mkdir -p "$(dirname "$OUT")"
if [ -z "$NAMES" ]; then
  if [ -f "$OUT" ]; then
    HAVE=$(jq -r '(.mcpServers // {}) | keys_unsorted | join(", ")' "$OUT" 2>/dev/null || echo "not a JSON object")
    echo "mcp servers: none in the definition. The file $OUT stays as it is (servers: ${HAVE:-none})"
  else
    echo '{"mcpServers":{}}' | sudo tee "$OUT" >/dev/null
    echo "mcp servers: none in the definition. Wrote an empty $OUT"
  fi
  exit 0
fi

if [ -f "$OUT" ] && [ "$NEW" = "$(cat "$OUT" 2>/dev/null)" ]; then
  STATE="same"
else
  STATE="written"
  if [ -f "$OUT" ]; then sudo cp -p "$OUT" "$OUT.bak"; STATE="written, the old file is $(basename "$OUT").bak"; fi
  # A rename replaces the file in one step, so a session that starts now reads a complete file.
  printf '%s\n' "$NEW" | sudo tee "$OUT.new" >/dev/null
  sudo mv -f "$OUT.new" "$OUT"
fi
sudo chown root:root "$OUT"
sudo chmod 644 "$OUT"
echo "mcp servers: $NAMES ($STATE, $OUT)"
