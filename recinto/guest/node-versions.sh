#!/bin/bash
# Runs inside the environment. Installs nvm, the Node versions of the definition and their package managers.
set -euo pipefail
. "$HOME/.config/recinto/environment.env"
# The pinned release of nvm, and the SHA-256 of the install script of its tag.
NVM_VERSION=0.41.0
NVM_INSTALL_SHA256=045932fe05f0d4247c946f2ec0ec4026dbfd8ce88a5f67ea28d8ea833227f48b
export NVM_DIR="$HOME/.nvm"

die() { echo "node-versions.sh: $*" >&2; exit 1; }
# nvm does not support the options -e and -u, so each call runs in a subshell without them.
nvm_do() { ( set +euo pipefail; . "$NVM_DIR/nvm.sh" --no-use; nvm "$@" ); }

[ -n "${RECINTO_NODE:-}" ] || die "the definition names no Node version"

if [ "$(nvm_do --version 2>/dev/null || true)" != "$NVM_VERSION" ]; then
  T=$(mktemp -d)
  curl -fsSL -o "$T/install.sh" "https://raw.githubusercontent.com/nvm-sh/nvm/v$NVM_VERSION/install.sh"
  echo "$NVM_INSTALL_SHA256  $T/install.sh" | sha256sum -c --quiet -
  # With PROFILE=/dev/null the installer changes no profile file. This script writes those lines.
  PROFILE=/dev/null bash "$T/install.sh" >/dev/null 2>&1 || die "nvm $NVM_VERSION did not install"
  rm -rf "$T"
fi

# A version that is installed stays as it is. A major version does not move to a newer release.
for v in $RECINTO_NODE; do
  [ "$(nvm_do version "$v" 2>/dev/null || true)" = N/A ] || continue
  OUT=$(nvm_do install --no-progress "$v" 2>&1) || { printf '%s\n' "$OUT" | tail -5 >&2; die "node $v did not install"; }
done
# The first version of the definition is the default.
FIRST="${RECINTO_NODE%% *}"
[ "$(cat "$NVM_DIR/alias/default" 2>/dev/null || true)" = "$FIRST" ] || nvm_do alias default "$FIRST" >/dev/null

# Each Node version has its own global packages, so each one gets the package managers.
for v in $RECINTO_NODE; do
  NODE=$(nvm_do which "$v" 2>/dev/null) && [ -x "$NODE" ] || die "node $v is not installed"
  BIN=$(dirname "$NODE")
  for tool in "pnpm@${RECINTO_PNPM:-}" "yarn@${RECINTO_YARN:-}"; do
    name="${tool%%@*}"; want="${tool#*@}"
    [ -n "$want" ] || continue
    if [ -x "$BIN/$name" ] && [ "$(PATH="$BIN:$PATH" "$BIN/$name" --version 2>/dev/null || true)" = "$want" ]; then continue; fi
    PATH="$BIN:$PATH" "$BIN/npm" install -g "$name@$want" >/dev/null 2>&1 || die "$name $want did not install for node $v"
  done
done

# ~/.profile serves a login shell and "bash -lc". BASH_ENV serves a bash that is neither.
LOAD='[ -r "$HOME/.local/share/recinto/guest/nvm-env.sh" ] && . "$HOME/.local/share/recinto/guest/nvm-env.sh"'
grep -q 'recinto/guest/nvm-env.sh' ~/.profile 2>/dev/null \
  || echo "$LOAD"' && export BASH_ENV="$HOME/.local/share/recinto/guest/nvm-env.sh"' >> ~/.profile
# ~/.bashrc serves an interactive shell that is not a login shell.
grep -q 'recinto/guest/nvm-env.sh' ~/.bashrc 2>/dev/null || echo "$LOAD" >> ~/.bashrc

INSTALLED=""
for d in "$NVM_DIR"/versions/node/v*; do [ ! -x "$d/bin/node" ] || INSTALLED="${INSTALLED:+$INSTALLED }$(basename "$d")"; done
echo "$(nvm_do version default) (default, nvm $(nvm_do --version); installed: $INSTALLED)"
