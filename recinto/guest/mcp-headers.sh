#!/bin/bash
# Runs inside the environment. Claude Code runs it at each connection to an MCP server of the
# managed file. It prints the Authorization header for the token in
# ~/.config/recinto/credentials/<credential>, as one JSON object. The token goes to stdout only.
set -euo pipefail
NAME="${1:-}"
case "$NAME" in
  ""|.|..|*[!A-Za-z0-9._-]*) echo "mcp-headers.sh: the credential name is not valid" >&2; exit 1 ;;
esac
FILE="$HOME/.config/recinto/credentials/$NAME"
TOKEN=$(cat "$FILE" 2>/dev/null || true)
# Remove the whitespace around the token and a leading "Bearer ".
TOKEN="${TOKEN#"${TOKEN%%[![:space:]]*}"}"
TOKEN="${TOKEN#[Bb]earer[[:space:]]}"
TOKEN="${TOKEN#"${TOKEN%%[![:space:]]*}"}"
TOKEN="${TOKEN%"${TOKEN##*[![:space:]]}"}"
[ -n "$TOKEN" ] || { echo "mcp-headers.sh: no token in ~/.config/recinto/credentials/$NAME" >&2; exit 1; }
# A header value is one line with no space.
case "$TOKEN" in
  *[[:space:][:cntrl:]]*) echo "mcp-headers.sh: the token in ~/.config/recinto/credentials/$NAME is not one word" >&2; exit 1 ;;
esac
# The token goes through a pipe, so it is never an argument of a process.
printf '%s' "$TOKEN" | jq -Rsc '{Authorization: ("Bearer " + .)}'
