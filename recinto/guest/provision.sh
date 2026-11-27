#!/bin/bash
# Runs inside the environment. Installs the toolchains, the agent CLI, the agent policy, the user
# settings of Claude Code, the MCP servers, the credential wiring and the services. It reads
# ~/.config/recinto/environment.env, which the bootstrap writes from the company definition.
# No secrets. Safe to run again.
set -euo pipefail
. "$HOME/.config/recinto/environment.env"
GUEST="$HOME/.local/share/recinto/guest"
export DEBIAN_FRONTEND=noninteractive
# What the Orca server reads once, when it starts: ~/.profile and the default Node version.
profile_state() { cat ~/.profile ~/.nvm/alias/default 2>/dev/null | cksum || true; }
PROFILE_BEFORE=$(profile_state)
# The PATH of all users, without the Node versions of nvm.
SYSTEM_PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

sudo apt-get update -qq
# shellcheck disable=SC2086
sudo apt-get install -y -qq build-essential git curl unzip jq tmux nodejs npm python3 python3-venv pipx $RECINTO_APT >/dev/null 2>&1
mkdir -p ~/.local/bin
# On a new VM the login shell started before this folder was there, so it is not on the PATH yet.
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$HOME/.local/bin:$PATH" ;; esac

# Go: the newest patch release of the minor version that the definition names, from go.dev.
if [ -n "${RECINTO_GO:-}" ]; then
  ARCH=$(dpkg --print-architecture)
  REL=$(curl -fsSL 'https://go.dev/dl/?mode=json&include=all' | jq -c --arg m "go$RECINTO_GO." --arg a "$ARCH" \
    '[.[] | select(.stable and (.version | startswith($m)))][0] | {version, file: (.files[] | select(.os == "linux" and .arch == $a and .kind == "archive"))}')
  WANT=$(jq -r .version <<<"$REL")
  HAVE=$(/usr/local/go/bin/go version 2>/dev/null | cut -d' ' -f3 || true)
  if [ "$HAVE" != "$WANT" ]; then
    T=$(mktemp -d)
    curl -fsSL -o "$T/go.tgz" "https://go.dev/dl/$(jq -r .file.filename <<<"$REL")"
    echo "$(jq -r .file.sha256 <<<"$REL")  $T/go.tgz" | sha256sum -c --quiet -
    sudo rm -rf /usr/local/go && sudo tar -C /usr/local -xzf "$T/go.tgz"
    rm -rf "$T"
  fi
  sudo ln -sf /usr/local/go/bin/go /usr/local/go/bin/gofmt /usr/local/bin/
fi

# Node package managers and the Claude Code CLI, for all users. sudo runs the npm of apt.
[ -z "${RECINTO_PNPM:-}" ] || [ "$(PATH="$SYSTEM_PATH" pnpm --version 2>/dev/null)" = "$RECINTO_PNPM" ] || sudo npm install -g "pnpm@$RECINTO_PNPM" >/dev/null 2>&1
[ -z "${RECINTO_YARN:-}" ] || [ "$(PATH="$SYSTEM_PATH" yarn --version 2>/dev/null)" = "$RECINTO_YARN" ] || sudo npm install -g "yarn@$RECINTO_YARN" >/dev/null 2>&1
command -v claude >/dev/null || sudo npm install -g @anthropic-ai/claude-code >/dev/null 2>&1
# The Node versions of the definition, with nvm. Without one, the Node of apt is the only Node.
NODE_STATE=""
[ -z "${RECINTO_NODE:-}" ] || NODE_STATE=$("$GUEST/node-versions.sh")
if [ -n "${RECINTO_BUN:-}" ] && [ "$(~/.bun/bin/bun --version 2>/dev/null)" != "$RECINTO_BUN" ]; then
  curl -fsSL https://bun.sh/install | bash -s "bun-v$RECINTO_BUN" >/dev/null 2>&1
fi
[ -x ~/.bun/bin/bun ] && ln -sf ~/.bun/bin/bun ~/.local/bin/bun

# Python tools that the repositories declare for their lint and pre-commit gates.
for t in ${RECINTO_PIPX:-}; do command -v "${t%%==*}" >/dev/null || pipx install -q "$t"; done
for v in ${RECINTO_PYTHON_EXTRA:-}; do command -v "python$v" >/dev/null || uv python install "$v"; done

# Swap file on the system disk, of the size that the definition names.
if [ "${RECINTO_SWAP_GIB:-0}" != 0 ]; then
  if [ "$(sudo stat -c %s /swapfile 2>/dev/null || echo 0)" != "$((RECINTO_SWAP_GIB * 1073741824))" ]; then
    sudo swapoff /swapfile 2>/dev/null || true
    sudo rm -f /swapfile
    sudo fallocate -l "${RECINTO_SWAP_GIB}G" /swapfile && sudo chmod 600 /swapfile && sudo mkswap -q /swapfile
  fi
  grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
  swapon --show=NAME --noheadings | grep -qx /swapfile || sudo swapon /swapfile
fi

# Data disk: the company's code lives here.
D=$(ls -d /mnt/lima-*-data | head -1)
sudo mkdir -p "$D/code/worktrees" && sudo chown "$(id -u):$(id -g)" "$D/code" "$D/code/worktrees"
git config --global --replace-all safe.directory "*"

# Agent policy. An existing policy file is never changed here: the admin owns it.
POLICY=/etc/claude-code/managed-settings.json
if [ ! -f "$POLICY" ]; then
  sudo mkdir -p /etc/claude-code
  echo '{"permissions":{"defaultMode":"auto","disableBypassPermissionsMode":"disable"}}' | sudo tee "$POLICY" >/dev/null
fi
# User settings of Claude Code: the layers of the developer, then the keys that Recinto owns. The
# code root is a working directory of every session, so a file tool needs no approval there.
SETTINGS_STATE=$("$GUEST/claude-settings.sh")
# MCP servers: only the servers in the managed file load. The servers come from the definition.
# Without a server in the definition, the admin owns the file, so an existing file stays.
MCP_STATE=$("$GUEST/mcp-servers.sh")

# Git and the forge CLI use the company token from one file. The admin places that file.
mkdir -p ~/.config/recinto/credentials && chmod 700 ~/.config/recinto ~/.config/recinto/credentials
case "$RECINTO_FORGE_KIND" in
  gitlab) FUSER=oauth2;         FVAR=GITLAB_TOKEN ;;
  github) FUSER=x-access-token; FVAR=GH_TOKEN ;;
  *) echo "Unknown forge kind: $RECINTO_FORGE_KIND"; exit 1 ;;
esac
git config --global "credential.https://$RECINTO_FORGE_HOST.helper" \
  "!f() { test \"\$1\" = get && echo \"username=$FUSER\" && echo \"password=\$(cat ~/.config/recinto/credentials/git-token 2>/dev/null)\"; }; f"
git config --global "url.https://$RECINTO_FORGE_HOST/.insteadOf" "git@$RECINTO_FORGE_HOST:"
grep -q 'recinto/credentials/git-token' ~/.profile 2>/dev/null \
  || echo "[ -r ~/.config/recinto/credentials/git-token ] && export $FVAR=\"\$(cat ~/.config/recinto/credentials/git-token)\"" >> ~/.profile

# kubectl, and the read-only kubeconfig that the admin places.
if [ "${RECINTO_KUBECTL:-false}" = true ]; then
  command -v kubectl >/dev/null || {
    V=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
    curl -fsSL -o /tmp/kubectl "https://dl.k8s.io/release/$V/bin/linux/$(dpkg --print-architecture)/kubectl" && sudo install -m 755 /tmp/kubectl /usr/local/bin/kubectl
  }
  grep -q 'recinto/credentials/kubeconfig-ro' ~/.profile 2>/dev/null \
    || echo '[ -r ~/.config/recinto/credentials/kubeconfig-ro ] && export KUBECONFIG=~/.config/recinto/credentials/kubeconfig-ro' >> ~/.profile
fi

# AWS CLI version 2, from the installer of AWS for the architecture of the VM.
if [ -n "${RECINTO_AWSCLI:-}" ]; then
  HAVE=$(aws --version 2>/dev/null | sed -n 's|^aws-cli/\([0-9.]*\) .*|\1|p' || true)
  if [ -z "$HAVE" ] || { [ "$RECINTO_AWSCLI" != true ] && [ "$HAVE" != "$RECINTO_AWSCLI" ]; }; then
    FILE="awscli-exe-linux-$(uname -m)"
    [ "$RECINTO_AWSCLI" = true ] || FILE="$FILE-$RECINTO_AWSCLI"
    T=$(mktemp -d)
    curl -fsSL -o "$T/awscli.zip" "https://awscli.amazonaws.com/$FILE.zip"
    unzip -q "$T/awscli.zip" -d "$T"
    sudo "$T/aws/install" --update >/dev/null
    rm -rf "$T"
  fi
fi

# Session variables of the definition: one block in ~/.profile that each run replaces.
SESSION_STATE=$("$GUEST/session-env.sh")

# Service: the Orca server starts with the VM. Stack containers do not start by themselves: an
# agent starts the stack that it needs, or runs start-stacks.sh.
sudo loginctl enable-linger "$(id -un)"
mkdir -p ~/.config/systemd/user
cat > ~/.config/systemd/user/recinto-orca.service <<UNIT
[Unit]
Description=Recinto: Orca server that the desktop pairs with

[Service]
ExecStart=/bin/bash -lc 'exec "$GUEST/orca-server.sh" run'
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
UNIT
systemctl --user disable -q recinto-stacks.service 2>/dev/null || true
rm -f ~/.config/systemd/user/recinto-stacks.service
systemctl --user daemon-reload
systemctl --user enable -q recinto-orca.service

EXTRA=""
[ -z "${RECINTO_YARN:-}" ] || EXTRA="$EXTRA | yarn $(PATH="$SYSTEM_PATH" yarn --version 2>/dev/null || echo none)"
[ -z "${RECINTO_AWSCLI:-}" ] || EXTRA="$EXTRA | aws $(aws --version 2>/dev/null | sed -n 's|^aws-cli/\([0-9.]*\) .*|\1|p' || true)"
echo "node ${NODE_STATE:-$(node --version)} | go $(go version 2>/dev/null | cut -d' ' -f3 | grep . || echo none) | python $(python3 --version | cut -d' ' -f2) | pnpm $(PATH="$SYSTEM_PATH" pnpm --version 2>/dev/null || echo none) | bun $(~/.local/bin/bun --version 2>/dev/null || echo none) | docker $(docker --version | cut -d' ' -f3 | tr -d ,) | claude $(claude --version | cut -d' ' -f1)$EXTRA"
echo "data disk: $D"
echo "memory: $(free -m | awk '/^Mem:/ { print $2 }') MiB, swap: $(free -m | awk '/^Swap:/ { print $2 }') MiB"
echo "git token placed: $([ -s ~/.config/recinto/credentials/git-token ] && echo yes || echo no) | kubeconfig placed: $([ -s ~/.config/recinto/credentials/kubeconfig-ro ] && echo yes || echo no) | crisol templates placed: $([ -d ~/.claude/skills/crisol-bootstrap/templates/crisol-feat ] && echo yes || echo no)"
echo "$SETTINGS_STATE"
echo "policy: $(jq -c . "$POLICY")"
echo "$MCP_STATE"
echo "$SESSION_STATE"
# The Orca server reads ~/.profile once. A server that runs keeps the old values until it restarts.
if [ "$PROFILE_BEFORE" != "$(profile_state)" ] && systemctl --user is-active -q recinto-orca.service; then
  echo "Restart needed: ~/.profile or the default Node version changed, and the Orca server read them when it started. The sessions that it starts get the change after a restart. Run on the Mac: recinto-bootstrap $RECINTO_COMPANY restart"
fi
