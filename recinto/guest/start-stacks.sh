#!/bin/bash
# Runs inside the environment, on demand. Starts the stack containers that the company definition
# names. Nothing runs it at the start of the VM. Each line of ~/.config/recinto/stacks is:
# repository, tab, command. Safe to run again.
set -uo pipefail
STACKS="$HOME/.config/recinto/stacks"
[ -s "$STACKS" ] || { echo "No stack is defined."; exit 0; }
D=$(ls -d /mnt/lima-*-data 2>/dev/null | head -1)
[ -n "$D" ] || { echo "The data disk is not mounted."; exit 1; }
for _ in $(seq 60); do docker info >/dev/null 2>&1 && break; sleep 2; done
docker info >/dev/null 2>&1 || { echo "Docker did not start."; exit 1; }
RC=0
while IFS=$'\t' read -r REPO CMD; do
  [ -n "$REPO" ] || continue
  if [ ! -d "$D/code/$REPO" ]; then echo "skip   $REPO (not cloned)"; continue; fi
  if (cd "$D/code/$REPO" && bash -c "$CMD") >/dev/null 2>&1; then echo "up     $REPO"; else echo "FAILED $REPO"; RC=1; fi
done < "$STACKS"
exit $RC
