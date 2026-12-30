#!/bin/bash
# Runs inside the environment. Builds the Claude Code user settings, ~/.claude/settings.json. It
# merges up to two optional layers on top of the file that is there: the company layer, then the
# personal layer, so the personal layer wins. The provision step copies the layers from the Mac to
# ~/.config/recinto/claude-settings. Then it applies the keys that Recinto owns: the code root as
# a working directory, and two deny rules that keep the file tools of every session out of the
# login folder of the ops agent. A layer cannot remove them. It also sets a default for the key
# tui, only when the file and the layers do not have it. No secrets. Safe to run again.
set -euo pipefail

die() { echo "claude-settings.sh: $*" >&2; exit 1; }

# RECINTO_DATA_DISK names another folder, for a test without a VM.
D="${RECINTO_DATA_DISK:-$(ls -d /mnt/lima-*-data 2>/dev/null | head -1 || true)}"
[ -n "$D" ] && [ -d "$D" ] || die "no data disk in the environment"
CS="$HOME/.claude/settings.json"
LAYERS="$HOME/.config/recinto/claude-settings"
# A rule for an absolute path starts with two slashes. One slash is relative to the settings file.
DENY_READ="Read(/$D/ops/login/**)"
DENY_EDIT="Edit(/$D/ops/login/**)"

if [ -s "$CS" ]; then OLD=$(cat "$CS"); else OLD='{"permissions":{"defaultMode":"auto"}}'; fi
jq -es 'length == 1 and (.[0] | type == "object")' <<<"$OLD" >/dev/null 2>&1 || die "$CS is not a JSON object. Nothing is written"

# Every layer is checked before the merge, so a wrong layer changes nothing.
FOUND=""
for name in company personal; do
  [ -f "$LAYERS/$name.json" ] || continue
  jq -es 'length == 1 and (.[0] | type == "object")' "$LAYERS/$name.json" >/dev/null 2>&1 \
    || die "the $name settings layer is not a JSON object. Nothing is written"
  # Orca owns the hooks of the settings file.
  jq -e 'has("hooks") | not' "$LAYERS/$name.json" >/dev/null \
    || die "the $name settings layer has the key hooks, which Orca owns. Nothing is written"
  FOUND="${FOUND:+$FOUND, }$name"
done

NEW="$OLD"
TUI_FROM=""
if jq -e 'has("tui")' <<<"$OLD" >/dev/null; then TUI_FROM="kept, the settings file has the key"; fi
for name in company personal; do
  [ -f "$LAYERS/$name.json" ] || continue
  NEW=$(jq -s '.[0] * .[1]' <(printf '%s\n' "$NEW") "$LAYERS/$name.json")
  if jq -e 'has("tui")' "$LAYERS/$name.json" >/dev/null; then TUI_FROM="from the $name layer"; fi
done
# With no key tui, a first session can stop at a notice about the renderer. A worker cannot answer it.
if [ -z "$TUI_FROM" ]; then
  NEW=$(jq '.tui = "fullscreen"' <<<"$NEW")
  TUI_FROM="default of Recinto, set now"
fi
NEW=$(jq --arg d "$D/code" --arg r "$DENY_READ" --arg e "$DENY_EDIT" '
  def with($v): if type != "array" then error("not a list") elif any(. == $v) then . else . + [$v] end;
  .permissions.additionalDirectories = ((.permissions.additionalDirectories // []) | with($d))
  | .permissions.deny = ((.permissions.deny // []) | with($r) | with($e))' <<<"$NEW" 2>/dev/null) && [ -n "$NEW" ] \
  || die "permissions, permissions.additionalDirectories or permissions.deny has the wrong type. Nothing is written"

# The file is written only when a value changes. The order of the keys and the layout do not count.
if [ -s "$CS" ] && [ "$(jq -cS . "$CS")" = "$(jq -cS . <<<"$NEW")" ]; then
  STATE=same
else
  mkdir -p "$HOME/.claude"
  # A rename replaces the file in one step, so a session that starts now reads a complete file.
  TMP=$(mktemp "$CS.XXXXXX")
  printf '%s\n' "$NEW" > "$TMP"
  mv -f "$TMP" "$CS"
  STATE=written
fi
echo "claude settings: $STATE ($CS) | layers merged: ${FOUND:-none}"
echo "code root: $D/code is a working directory of every Claude Code session"
echo "deny rules: $DENY_READ and $DENY_EDIT"
echo "tui: $(jq -r '.tui | tostring' <<<"$NEW") ($TUI_FROM)"
