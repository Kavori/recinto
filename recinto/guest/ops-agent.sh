#!/bin/bash
# Runs inside the environment. Sets up and checks the folder of the ops agent. The ops agent is a
# plain Claude Code session in the folder ops of the data disk, next to the code root. The ops step
# copies the template and the optional company layer to ~/.config/recinto/ops-agent and gives the
# values of the definition as arguments. This script reads no token and prints none.
#   folder                                         Print the path of the ops folder.
#   setup <company> <kind> <host> <group> <repos>  Write the role file, the folders, the git config,
#                                                  the settings and the trust entry.
#   status <kind> <host>                           Print the state. Change nothing.
#   has-login <kind> <host>                        Exit with status 0 when the ops login works.
#   login <kind> <host>                            Log glab in with the token that is on stdin.
# Safe to run again.
set -euo pipefail

die() { echo "ops-agent.sh: $*" >&2; exit 1; }

# RECINTO_DATA_DISK names another folder, for a test without a VM.
D="${RECINTO_DATA_DISK:-$(ls -d /mnt/lima-*-data 2>/dev/null | head -1 || true)}"
[ -n "$D" ] && [ -d "$D" ] || die "no data disk in the environment"
OPS="$D/ops"
CODE="$D/code"
STAGE="$HOME/.config/recinto/ops-agent"
ROLE="$OPS/CLAUDE.md"
SETTINGS="$OPS/.claude/settings.json"
LOGIN="$OPS/login"
GITCONFIG="$LOGIN/gitconfig"
KUBE_RO="$HOME/.config/recinto/credentials/kubeconfig-ro"
KUBE_EXEC="$LOGIN/kubeconfig-exec"
ENV_LIST="$STAGE/session-env"
ENV_KEYS="$OPS/.claude/recinto-env-keys"
STATE="$HOME/.claude.json"
KIND=""
HOST=""

# Print the variable that holds the token of the coder for this forge kind.
token_var() {
  case "$1" in
    gitlab) echo GITLAB_TOKEN ;;
    github) echo GH_TOKEN ;;
    *) die "unknown forge kind: $1" ;;
  esac
}

# Write stdin to the file $1 when the content differs. Print "written" or "same".
put() {
  local new
  new=$(cat)
  if [ -f "$1" ] && [ "$new" = "$(cat "$1")" ]; then echo same; return 0; fi
  # A rename replaces the file in one step, so a session that starts now reads a complete file.
  printf '%s\n' "$new" > "$1.new"
  mv -f "$1.new" "$1"
  echo written
}

# Run glab as the ops session does: with the four variables of its settings file. The empty token
# variable hides the token of the coder that ~/.profile exports.
ops_glab() {
  env "GLAB_CONFIG_DIR=$LOGIN/glab" "GIT_CONFIG_GLOBAL=$GITCONFIG" "KUBECONFIG=$KUBE_RO" "$(token_var "$KIND")=" glab "$@"
}
# Only the exit status counts. The token is never printed.
has_login() {
  [ "$KIND" = gitlab ] && command -v glab >/dev/null && [ -d "$LOGIN/glab" ] || return 1
  ops_glab auth status --hostname "$HOST" >/dev/null 2>&1
}
# Print whether the settings file of the ops folder has the four variables with the right values.
settings_state() {
  jq -e --arg g "$LOGIN/glab" --arg c "$GITCONFIG" --arg k "$KUBE_RO" --arg v "$(token_var "$KIND")" \
    '.env.GLAB_CONFIG_DIR == $g and .env.GIT_CONFIG_GLOBAL == $c and .env.KUBECONFIG == $k and .env[$v] == ""' \
    "$SETTINGS" >/dev/null 2>&1 && echo "has the four variables" || echo "NOT right. Run the ops step"
}
# Print the lines about the logins. The setup and the status print the same lines.
print_logins() {
  local login=missing
  ! has_login || login=works
  [ "$KIND" = gitlab ] || login="not checked, the ops agent supports the forge kind gitlab only"
  echo "ops login    $login ($LOGIN/glab)"
  echo "ops cluster  read-only kubeconfig $([ -s "$KUBE_RO" ] && echo placed || echo missing) ($KUBE_RO)"
  # A reserved credential is login/reserved-<name>. kubeconfig-exec is the name of an older version.
  local f reserved=none
  for f in "$LOGIN"/reserved-* "$KUBE_EXEC"; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    reserved=present
    echo "ops reserved PRESENT ($f). It must be there only while an approved plan runs. Remove it when no plan runs"
  done
  [ "$reserved" = present ] || echo "ops reserved none, as it must be outside an approved plan"
}
# Print the variables that the ops step wrote from ops.session_env, and the state of each file in login/.
print_env() {
  local k v names="" files=""
  [ -s "$ENV_KEYS" ] || return 0
  while IFS= read -r k; do
    names="${names:+$names, }$k"
    v=$(jq -r --arg k "$k" '.env[$k] // ""' "$SETTINGS" 2>/dev/null || true)
    case "$v" in "$LOGIN"/*) files="$files, file login/${v#"$LOGIN"/} $([ -s "$v" ] && echo placed || echo missing)" ;; esac
  done < "$ENV_KEYS"
  echo "ops env      $names$files"
}

cmd_setup() {
  [ $# = 5 ] || die "setup needs the company, the forge kind, the host, the group and the repositories"
  local co="$1" group="$4" repos="$5" v tmpl layer drop rendered role old new folder_state role_state git_state settings_file_state trust_state tmp
  local line name value want='{}' prev='[]' removed
  KIND="$2"; HOST="$3"
  [ "$KIND" = gitlab ] || die "the ops agent supports the forge kind gitlab only"
  # sed renders the template, so a value must not hold a character that sed reads as a command.
  for v in "$co" "$HOST" "$group" "${repos:-none}" "$OPS" "$CODE"; do
    [[ "$v" =~ ^[A-Za-z0-9\ ,._/:-]+$ ]] || die "a value or a path has a character that is not allowed"
  done
  tmpl="$STAGE/ops-agent.md.tmpl"; layer="$STAGE/ops.md"
  [ -f "$tmpl" ] || die "no template at $tmpl. Run the ops step of recinto-bootstrap"

  # Everything is computed before the first write, so a wrong input changes nothing.
  # A block that starts with {{#OPS_REPOSITORIES}} stays only with a repository, and one with {{^OPS_REPOSITORIES}} only without.
  if [ -n "$repos" ]; then drop='\^'; else drop='#'; fi
  rendered=$(sed -e "/^{{${drop}OPS_REPOSITORIES}}\$/,/^{{\/OPS_REPOSITORIES}}\$/d" \
    -e '/^{{#OPS_REPOSITORIES}}$/d' -e '/^{{\^OPS_REPOSITORIES}}$/d' -e '/^{{\/OPS_REPOSITORIES}}$/d' \
    -e "s|{{COMPANY}}|$co|g" -e "s|{{FORGE_GROUP}}|$group|g" -e "s|{{OPS_REPOSITORIES}}|$repos|g" \
    -e "s|{{OPS_FOLDER}}|$OPS|g" -e "s|{{CODE_ROOT}}|$CODE|g" "$tmpl")
  ! grep -q '{{' <<<"$rendered" || die "the template has a placeholder that this script does not know"
  role=$(printf '<!-- recinto: generic -->\n%s' "$rendered")
  [ ! -f "$layer" ] || role=$(printf '%s\n\n<!-- recinto: company -->\n%s' "$role" "$(cat "$layer")")
  # The variables of ops.session_env. The bootstrap applies the same rules on the Mac.
  [ -f "$ENV_LIST" ] || ENV_LIST=/dev/null
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    name="${line%%=*}"; value="${line#*=}"
    [[ "$line" == *=* ]] && [[ "$name" =~ ^[A-Z][A-Z0-9_]*$ ]] || die "a line of $ENV_LIST has no valid name. The step changed nothing"
    if [[ "$name" =~ TOKEN|SECRET|PASSWORD|_KEY$ ]]; then die "the name $name looks like a secret. The step changed nothing"; fi
    case "$name" in GLAB_CONFIG_DIR|GIT_CONFIG_GLOBAL|KUBECONFIG) die "the ops step owns the variable $name. The step changed nothing" ;; esac
    # A value that starts with login/ is a file in the login folder. One with ~/ is a path in the home folder.
    case "$value" in
      login/*) value="${value#login/}"; [[ "$value" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "the value of $name must be one file name in login/. The step changed nothing"; v="$LOGIN/" ;;
      \~/*) value="${value#\~/}"; v="$HOME/" ;;
      *) v="" ;;
    esac
    [[ "$value" =~ ^[A-Za-z0-9\ ._/@=:+-]*$ ]] || die "the value of $name has a character that is not allowed. The step changed nothing"
    want=$(jq -c --arg k "$name" --arg v "$v$value" '. + {($k): $v}' <<<"$want")
  done < "$ENV_LIST"
  # The keys that an earlier run wrote. A key that is not in this list belongs to a person and stays.
  [ ! -s "$ENV_KEYS" ] || prev=$(jq -Rnc '[inputs | select(length > 0)]' "$ENV_KEYS")
  removed=$(jq -rn --argjson want "$want" --argjson prev "$prev" '$prev - ($want | keys) | join(", ")')
  if [ -s "$SETTINGS" ]; then old=$(cat "$SETTINGS"); else old='{}'; fi
  # The four variables of the ops identity come last, so a definition cannot override them.
  new=$(jq --arg g "$LOGIN/glab" --arg c "$GITCONFIG" --arg k "$KUBE_RO" --arg v "$(token_var "$KIND")" --argjson want "$want" --argjson prev "$prev" \
    'if type != "object" then error("not an object") else . end
     | reduce ($prev - ($want | keys))[] as $r (.; del(.env[$r]))
     | .env = ((.env // {}) + $want)
     | .env.GLAB_CONFIG_DIR = $g | .env.GIT_CONFIG_GLOBAL = $c | .env.KUBECONFIG = $k | .env[$v] = ""' <<<"$old" 2>/dev/null) && [ -n "$new" ] \
    || die "$SETTINGS is not a JSON object. The step changed nothing"
  [ ! -f "$STATE" ] || jq -e 'type == "object"' "$STATE" >/dev/null 2>&1 || die "$STATE is not a JSON object. The step changed nothing"

  # The data disk belongs to root, so the first run makes the folder with sudo.
  folder_state=present
  if [ ! -d "$OPS" ]; then
    mkdir -p "$OPS" 2>/dev/null || { sudo mkdir -p "$OPS" && sudo chown "$(id -u):$(id -g)" "$OPS"; }
    folder_state=created
  fi
  mkdir -p "$LOGIN/glab" "$OPS/repos" "$OPS/records" "$OPS/.claude"
  chmod 700 "$LOGIN" "$LOGIN/glab"

  # Recinto owns the role file, so each run makes it equal to the template and the company layer.
  role_state=$(printf '%s\n' "$role" | put "$ROLE")
  chmod 644 "$ROLE"

  # Git of the ops agent uses the ops login over HTTPS. The empty helper clears each earlier helper.
  git_state=$(umask 077; put "$GITCONFIG" <<EOF
[include]
    path = ~/.gitconfig
[credential "https://$HOST"]
    helper =
    helper = !glab auth git-credential
[url "https://$HOST/"]
    insteadOf = git@$HOST:
    insteadOf = ssh://git@$HOST/
EOF
  )
  chmod 600 "$GITCONFIG"

  settings_file_state=$(printf '%s\n' "$new" | put "$SETTINGS")
  if [ "$want" = '{}' ]; then rm -f "$ENV_KEYS"; else jq -r 'keys[]' <<<"$want" | put "$ENV_KEYS" >/dev/null; fi

  # Claude Code asks no trust question in a folder that has this entry. The folder is not a git
  # repository, so the key is the path of the folder.
  [ -f "$STATE" ] || { echo '{}' > "$STATE"; chmod 600 "$STATE"; }
  if [ "$(jq -r --arg p "$OPS" '.projects[$p].hasTrustDialogAccepted // false' "$STATE")" = true ]; then
    trust_state=same
  else
    if pgrep -x claude >/dev/null; then echo "Warning: a Claude Code session runs. It can overwrite the trust entry. Run again after it stops."; fi
    tmp=$(mktemp "$STATE.XXXXXX")
    jq --arg p "$OPS" '.projects[$p] = ((.projects[$p] // {}) + {hasTrustDialogAccepted: true})' "$STATE" > "$tmp"
    chmod 600 "$tmp"
    mv "$tmp" "$STATE"
    trust_state=added
  fi

  echo "ops folder   $folder_state ($OPS)"
  echo "ops role     $role_state ($ROLE), company layer $([ -f "$layer" ] && echo added || echo absent)"
  echo "ops folders  login (mode $(stat -c %a "$LOGIN" 2>/dev/null || stat -f %Lp "$LOGIN")), repos, records"
  echo "ops git      $git_state ($GITCONFIG)"
  echo "ops settings $settings_file_state ($SETTINGS)"
  print_env
  [ -z "$removed" ] || echo "ops env      removed from the settings: $removed"
  echo "ops trust    $trust_state ($STATE)"
  print_logins
}

cmd_status() {
  [ $# = 2 ] || die "status needs the forge kind and the host"
  KIND="$1"; HOST="$2"
  if [ ! -d "$OPS" ]; then
    echo "ops folder   absent ($OPS). Run the ops step"
    return 0
  fi
  echo "ops folder   present ($OPS)"
  echo "ops role     $([ -s "$ROLE" ] && echo present || echo "absent. Run the ops step") ($ROLE)"
  echo "ops settings $(settings_state) ($SETTINGS)"
  print_env
  print_logins
}

cmd_login() {
  [ $# = 2 ] || die "login needs the forge kind and the host"
  local flag=""
  KIND="$1"; HOST="$2"
  [ "$KIND" = gitlab ] || die "the ops agent supports the forge kind gitlab only"
  command -v glab >/dev/null || die "glab is not installed in the environment"
  [ -d "$LOGIN/glab" ] || die "no ops folder at $OPS. Run the ops step first"
  # A newer glab can store the token in a keyring. This flag keeps the token in the config file.
  ! glab auth login --help 2>&1 | grep -q -e --insecure-storage || flag=--insecure-storage
  umask 077
  # glab does not store a login while a token variable is set, so the login runs without them.
  env -u GITLAB_TOKEN -u GITLAB_ACCESS_TOKEN -u OAUTH_TOKEN "GLAB_CONFIG_DIR=$LOGIN/glab" \
    glab auth login --hostname "$HOST" --stdin ${flag:+"$flag"} >/dev/null 2>&1 || die "glab did not accept the token"
  has_login || die "glab stored the login, but the check with the variables of the ops session fails"
  echo "ops login    works ($LOGIN/glab)"
}

case "${1:-}" in
  folder) echo "$OPS" ;;
  setup) shift; cmd_setup "$@" ;;
  status) shift; cmd_status "$@" ;;
  has-login) [ $# = 3 ] || die "has-login needs the forge kind and the host"; KIND="$2"; HOST="$3"; has_login ;;
  login) shift; cmd_login "$@" ;;
  *) die "use: folder, setup, status, has-login or login" ;;
esac
