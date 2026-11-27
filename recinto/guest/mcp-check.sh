#!/bin/bash
# Runs inside the environment. The check step sends the MCP servers of the definition on stdin: one
# line for each server, with the name, the URL and the credential name. For each server it prints
# whether the token file is present, whether the managed file has the server, and the HTTP status
# code of an MCP initialize request. It never prints a header or a token. It changes nothing.
set -uo pipefail
GUEST="$HOME/.local/share/recinto/guest"
# RECINTO_MCP_FILE names another file, for a test without a VM.
MANAGED="${RECINTO_MCP_FILE:-/etc/claude-code/managed-mcp.json}"
INIT='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"recinto-check","version":"1"}}}'

while IFS=$'\t' read -r name url cred; do
  [ -n "$name" ] && [ -n "$url" ] && [ -n "$cred" ] || continue
  if [ -s "$HOME/.config/recinto/credentials/$cred" ]; then token=present; else token=missing; fi
  if jq -e --arg n "$name" --arg u "$url" '.mcpServers[$n].url == $u' "$MANAGED" >/dev/null 2>&1; then managed=yes; else managed="no (run the provision step)"; fi
  code="not sent"
  if header=$("$GUEST/mcp-headers.sh" "$cred" 2>/dev/null </dev/null); then
    # curl reads the header from stdin, so the token is never an argument of a process. The code
    # 000 means that no HTTP answer came.
    code=$(jq -r 'to_entries[] | .key + ": " + .value' <<<"$header" \
      | curl -s -o /dev/null -w '%{http_code}' --connect-timeout 4 --max-time 8 -X POST -H @- \
          -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
          --data "$INIT" "$url" 2>/dev/null) || true
    code="HTTP ${code:-000}"
  fi
  header=""
  echo "mcp          $name: token $token ($cred), managed file $managed, initialize $code"
done
