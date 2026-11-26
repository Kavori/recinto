#!/bin/bash
# Copies bin/ and guest/ of this folder into the installed copy that the Mac runs.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${RECINTO_HOME:-$HOME/.config/recinto}"

die() { echo "install.sh: $*" >&2; exit 1; }

[ -d "$SRC/bin" ] && [ -d "$SRC/guest" ] || die "bin/ and guest/ must be next to this script"
[ -d "$DEST" ] || { mkdir -p "$DEST"; chmod 700 "$DEST"; }
[ ! "$SRC" -ef "$DEST" ] || die "the source and the destination are the same folder"

tmp=""
trap 'rm -f "$tmp"' EXIT

echo "from $SRC"
echo "to   $DEST"
for dir in bin guest; do
  mkdir -p "$DEST/$dir"
  for src in "$SRC/$dir"/*; do
    [ -f "$src" ] || continue
    name=$(basename "$src")
    dest="$DEST/$dir/$name"
    if [ -f "$dest" ] && [ -x "$dest" ] && cmp -s "$src" "$dest"; then
      echo "same     $dir/$name"
      continue
    fi
    if [ -e "$dest" ]; then state="updated "; else state="new     "; fi
    # A rename replaces the file in one step, so a command that runs now keeps its old file.
    tmp=$(mktemp "$dest.XXXXXX")
    cat "$src" > "$tmp"
    chmod 755 "$tmp"
    mv -f "$tmp" "$dest"
    echo "$state $dir/$name"
  done
  for dest in "$DEST/$dir"/*; do
    [ -e "$dest" ] || continue
    name=$(basename "$dest")
    [ -e "$SRC/$dir/$name" ] || echo "extra    $dir/$name (not in the repository, left in place)"
  done
done
echo "Not touched: companies/ and environments/"
