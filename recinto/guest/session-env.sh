#!/bin/bash
# Runs inside the environment. Writes the session variables as one block in ~/.profile.
set -euo pipefail
LIST="$HOME/.config/recinto/session-env"
PROFILE="$HOME/.profile"
BEGIN='# >>> recinto session env: the provision step replaces this block >>>'
END='# <<< recinto session env <<<'

die() { echo "session-env.sh: $*" >&2; exit 1; }

# The list is absent on an environment that an older bootstrap provisioned.
[ -f "$LIST" ] || LIST=/dev/null
NL=$'\n'
BLOCK=""
NAMES=""
while IFS= read -r line; do
  [ -n "$line" ] || continue
  name="${line%%=*}"; value="${line#*=}"
  # The bootstrap applies the same rules on the Mac. This check keeps a wrong list out of ~/.profile.
  [[ "$line" == *=* ]] && [[ "$name" =~ ^[A-Z][A-Z0-9_]*$ ]] || die "a line of $LIST has no valid name. Nothing is written"
  if [[ "$name" =~ TOKEN|SECRET|PASSWORD|_KEY$ ]]; then die "the name $name looks like a secret. Nothing is written"; fi
  # A value that starts with ~/ is a path in the home folder of the user of this environment.
  case "$value" in \~/*) prefix="\$HOME/"; value="${value#\~/}" ;; *) prefix="" ;; esac
  [[ "$value" =~ ^[A-Za-z0-9\ ._/@=:+-]*$ ]] || die "the value of $name has a character that is not allowed. Nothing is written"
  BLOCK="$BLOCK${NL}export $name=\"$prefix$value\""
  NAMES="${NAMES:+$NAMES, }$name"
done < "$LIST"
[ -z "$BLOCK" ] || BLOCK="$BEGIN$BLOCK$NL$END"

OLD=""
[ ! -f "$PROFILE" ] || OLD=$(cat "$PROFILE")
# A block with one marker only would make the replacement delete lines of the user.
B=$(grep -cxF "$BEGIN" <<<"$OLD" || true); E=$(grep -cxF "$END" <<<"$OLD" || true)
[ "$B" = "$E" ] && [ "$B" -le 1 ] || die "the block in $PROFILE is not complete, or it is there twice. Correct the file. Nothing is written"

if [ "$B" = 1 ]; then
  # The new block takes the place of the old block, so the other lines keep their order.
  NEW=$(BLOCK="$BLOCK" awk -v b="$BEGIN" -v e="$END" '
    $0 == b { skip = 1; if (ENVIRON["BLOCK"] != "") print ENVIRON["BLOCK"]; next }
    $0 == e { skip = 0; next }
    !skip' <<<"$OLD")
else
  NEW="$OLD"
  [ -z "$BLOCK" ] || NEW="${OLD:+$OLD$NL}$BLOCK"
fi

if [ "$NEW" = "$OLD" ]; then
  echo "session env: ${NAMES:-none in the definition} (same, $PROFILE)"
  exit 0
fi
# A rename replaces the file in one step, so a shell that starts now reads a complete file.
TMP=$(mktemp "$PROFILE.XXXXXX")
printf '%s\n' "$NEW" > "$TMP"
[ ! -f "$PROFILE" ] || chmod "$(stat -c %a "$PROFILE" 2>/dev/null || stat -f %Lp "$PROFILE")" "$TMP"
mv -f "$TMP" "$PROFILE"
if [ -n "$NAMES" ]; then STATE=written; else STATE=removed; fi
echo "session env: ${NAMES:-none in the definition} ($STATE, $PROFILE)"
