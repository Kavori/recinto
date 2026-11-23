#!/bin/sh
# git credential helper: prints the token from an env var that direnv loaded for this company folder.
# Usage (in gitconfig): helper = !~/.config/git/company/token-helper.sh <ENV_VAR> <username>
# Only answers "get"; ignores "store"/"erase" so nothing is ever written to disk or Keychain.
var="$1"; user="$2"; action="$3"
[ "$action" = "get" ] || exit 0
eval "tok=\${$var:-}"
[ -n "$tok" ] || exit 0
printf 'username=%s\npassword=%s\n' "$user" "$tok"
