#!/bin/bash
# Runs inside the environment, after the admin placed the git token. Clones the repositories that
# the company definition names. Safe to run again.
set -euo pipefail
. "$HOME/.config/recinto/environment.env"
BASE="$(ls -d /mnt/lima-*-data | head -1)/code"
GROUP="https://$RECINTO_FORGE_HOST/$RECINTO_FORGE_GROUP"
RC=0
for r in $RECINTO_REPOS; do
  if [ -d "$BASE/$r/.git" ]; then echo "have   $r"; continue; fi
  mkdir -p "$BASE/$(dirname "$r")"
  if git clone -q "$GROUP/$r.git" "$BASE/$r" 2>/dev/null; then echo "cloned $r"; else echo "FAILED $r"; RC=1; fi
done
exit $RC
