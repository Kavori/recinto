#!/bin/bash
# Copies bin/, guest/ and ops/ of this folder into the installed copy that the Mac runs. The folder
# ops/ goes to ops-templates/, because ops/ in the installed copy can hold a login of the old
# setup. It never touches the files of the developer: companies/, environments/, ops/,
# developer.md and the settings layers, which are claude-settings.json and
# environments/<id>/claude-settings.json.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${RECINTO_HOME:-$HOME/.config/recinto}"

die() { echo "install.sh: $*" >&2; exit 1; }

[ -d "$SRC/bin" ] && [ -d "$SRC/guest" ] && [ -d "$SRC/ops" ] || die "bin/, guest/ and ops/ must be next to this script"
[ -d "$DEST" ] || { mkdir -p "$DEST"; chmod 700 "$DEST"; }
[ ! "$SRC" -ef "$DEST" ] || die "the source and the destination are the same folder"

tmp=""
trap 'rm -f "$tmp"' EXIT

echo "from $SRC"
echo "to   $DEST"
for pair in bin:bin guest:guest ops:ops-templates; do
  from="${pair%%:*}"; dir="${pair##*:}"
  mkdir -p "$DEST/$dir"
  for src in "$SRC/$from"/*; do
    [ -f "$src" ] || continue
    name=$(basename "$src")
    dest="$DEST/$dir/$name"
    # A script keeps its execute bit. A text file gets none.
    if [ -x "$src" ]; then mode=755; else mode=644; fi
    if [ -f "$dest" ] && cmp -s "$src" "$dest" && [ "$(stat -f %Lp "$dest")" = "$mode" ]; then
      echo "same     $dir/$name"
      continue
    fi
    if [ -e "$dest" ]; then state="updated "; else state="new     "; fi
    # A rename replaces the file in one step, so a command that runs now keeps its old file.
    tmp=$(mktemp "$dest.XXXXXX")
    cat "$src" > "$tmp"
    chmod "$mode" "$tmp"
    mv -f "$tmp" "$dest"
    echo "$state $dir/$name"
  done
  for dest in "$DEST/$dir"/*; do
    [ -e "$dest" ] || continue
    name=$(basename "$dest")
    [ -e "$SRC/$from/$name" ] || echo "extra    $dir/$name (not in the repository, left in place)"
  done
done
echo "Not touched: companies/, environments/ (with each claude-settings.json), ops/, developer.md and claude-settings.json"
