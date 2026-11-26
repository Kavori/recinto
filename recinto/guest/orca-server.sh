#!/bin/bash
# Runs inside the environment. Installs or runs the Orca server that the desktop pairs with.
# The server version must match the desktop version.
# Usage: orca-server.sh version | install <version> | run
set -euo pipefail
. "$HOME/.config/recinto/environment.env"
ROOT="${RECINTO_ORCA_ROOT:-$HOME/orca-server}"
case "$(uname -m)" in aarch64) ARCH=arm64 ;; x86_64) ARCH=x64 ;; *) echo "Unknown architecture"; exit 1 ;; esac

case "${1:-}" in
  version)
    if [ -L "$ROOT/current" ]; then awk 'NR == 1 { print $2 }' "$ROOT/current/VERSION"; else echo none; fi
    ;;
  install)
    V=${2:?version}
    DIR="$ROOT/orca-server-$V-linux-$ARCH"
    if [ ! -x "$DIR/bin/orca-ide" ]; then
      BASE="https://github.com/stablyai/orca/releases/download/v$V"
      FILE="orca-server-linux-$ARCH.tar.gz"
      T=$(mktemp -d)
      curl -fsSL -o "$T/$FILE" "$BASE/$FILE"
      curl -fsSL -o "$T/sums" "$BASE/orca-server-sha256sums.txt"
      (cd "$T" && grep " $FILE\$" sums | sha256sum -c --quiet -)
      mkdir -p "$T/x" "$ROOT" && tar -xzf "$T/$FILE" -C "$T/x"
      rm -rf "$DIR" && mv "$T/x"/* "$DIR"
      rm -rf "$T"
    fi
    ln -sfn "$DIR" "$ROOT/current"
    echo "Orca server $("$0" version) is the current version."
    ;;
  run)
    cd "$HOME"
    # Lima mounts the data disk after the user services start, so wait for it.
    for _ in $(seq 60); do ls -d /mnt/lima-*-data/code >/dev/null 2>&1 && break; sleep 2; done
    exec "$ROOT/current/bin/orca-ide" serve --port "$RECINTO_ORCA_PORT" --bind 0.0.0.0 --pairing-address 127.0.0.1 --json
    ;;
  *)
    echo "Usage: orca-server.sh version | install <version> | run"; exit 2
    ;;
esac
