#!/bin/bash
# Runs inside the environment, after the admin placed the git token. Clones the repositories that
# the company definition names. A failed clone prints its reason and does not stop the others.
# The exit status is 1 when a clone failed. Safe to run again.
set -euo pipefail
. "$HOME/.config/recinto/environment.env"
# RECINTO_DATA_DISK names another folder, for a test without a VM.
BASE="${RECINTO_DATA_DISK:-$(ls -d /mnt/lima-*-data | head -1)}/code"
GROUP="https://$RECINTO_FORGE_HOST/$RECINTO_FORGE_GROUP"
# A missing credential fails at once. It does not wait for input.
export GIT_TERMINAL_PROMPT=0

# Print the reason of a failed clone from the output of git, with no credential of a URL.
reason() {
  local clean lines
  clean=$(sed -E 's#://[^/[:space:]]*@#://#g' <<<"$1")
  lines=$(grep -E '^(remote|fatal):' <<<"$clean" | head -5 || true)
  [ -n "$lines" ] || lines=$(tail -3 <<<"$clean")
  [ -z "$lines" ] || printf '%s\n' "$lines" | sed 's/^/       /'
  if grep -qiE '(^|[^0-9])403([^0-9]|$)|permission|access denied' <<<"$lines"; then
    echo "       Hint: the token of the coder does not cover this project, or it lacks this permission. Correct the token, place it again, then run the repos step again."
  fi
}

RC=0
for r in $RECINTO_REPOS; do
  if [ -d "$BASE/$r/.git" ]; then echo "have   $r"; continue; fi
  mkdir -p "$BASE/$(dirname "$r")"
  if ERR=$(git clone -q "$GROUP/$r.git" "$BASE/$r" 2>&1 >/dev/null); then
    echo "cloned $r"
  else
    echo "FAILED $r"
    reason "$ERR"
    RC=1
  fi
done
exit $RC
