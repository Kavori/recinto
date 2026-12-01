#!/usr/bin/env bash
# company-isolation installer for Claude Code on macOS.
#
#   ./install.sh                 plan: show every change as a diff, touch nothing
#   APPLY=1 ./install.sh         apply the plan (backs up every file first)
#   ./install.sh rollback [TS]   restore the backup TS (default: the latest one)
#   ./install.sh generate DIR    only write the generated files into DIR
#   ./install.sh status          show what is installed and which token files exist
#
# Config: $CONFIG (default ~/.config/company-isolation/companies.json).
# Works with the macOS system bash (3.2). Never reads, prints or writes tokens.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
APPDIR="$HOME/.config/company-isolation"
CONFIG="${CONFIG:-$APPDIR/companies.json}"
STATE="$APPDIR/state/backups"
BEGIN="# >>> company-isolation (managed, do not edit) >>>"
END="# <<< company-isolation <<<"
APPLY="${APPLY:-0}"

say()  { printf '%s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# Hide anything that looks like a secret if it ever shows up in a diff of an existing file.
redact() {
  sed -E \
    -e 's/(gh[pousr]_|github_pat_)[A-Za-z0-9_]+/\1<redacted>/g' \
    -e 's/glpat-[A-Za-z0-9_-]+/glpat-<redacted>/g' \
    -e 's/ATATT[A-Za-z0-9_=-]+/ATATT<redacted>/g' \
    -e 's/(Bearer )[A-Za-z0-9._~+\/=-]{12,}/\1<redacted>/g' \
    -e 's/((TOKEN|SECRET|PASSWORD|API_KEY|APIKEY)[A-Z_]*["]?[:=][ ]*["]?)[^"$ ][^" ]*/\1<redacted>/g'
}

prereqs() {
  [ "${SKIP_PREREQS:-0}" = 1 ] && { warn "SKIP_PREREQS=1 (test mode): not checking tools"; return; }
  local missing=""
  for t in claude direnv jq git python3 zsh; do
    command -v "$t" >/dev/null 2>&1 || missing="$missing $t"
  done
  [ -f "$CONFIG" ] || die "config not found: $CONFIG (copy examples/companies.example.json there and edit it)"
  for t in $(python3 -c 'import json,sys
c=json.load(open(sys.argv[1]))
k={"github":"gh","gitlab":"glab"}
print(" ".join(sorted({k[g["kind"]] for x in c["companies"] for g in x.get("git",[]) if g["kind"] in k})))' "$CONFIG"); do
    command -v "$t" >/dev/null 2>&1 || missing="$missing $t"
  done
  [ -z "$missing" ] || die "missing tools:$missing (brew install ...)"
  if [ "$(uname -s)" != Darwin ]; then warn "not macOS: the sandbox settings target macOS Seatbelt"; fi
  local v; v="$(claude --version 2>/dev/null | awk '{print $1}')"
  say "claude $v, direnv $(direnv version), git $(git --version | awk '{print $3}')"
}

generate() {  # generate OUT
  local out="$1"
  mkdir -p "$out"
  local us=()
  [ -f "$HOME/.claude/settings.json" ] && us=(--user-settings "$HOME/.claude/settings.json")
  python3 "$HERE/lib/generate.py" "$CONFIG" "$out" --home "$HOME" --scan ${us[@]+"${us[@]}"}
  find "$out" -name '*.json' -type f | while read -r f; do
    jq empty "$f" || die "generated invalid JSON: $f"
  done
}

# Replace the managed block in a text file (or append it). Prints the new content.
with_block() {  # with_block TARGET BLOCKFILE
  local target="$1" block="$2"
  if [ -f "$target" ]; then
    awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1;next} skip&&$0==e{skip=0;next} !skip' "$target"
  fi
  cat "$block"
}

# Build the list of planned writes: lines "TARGET<TAB>NEWFILE<TAB>MODE"
plan_list() {  # plan_list OUT LISTFILE
  local out="$1" list="$2" rel mode
  : > "$list"
  (cd "$out" && find . -type f | sed 's|^\./||' | sort) | while read -r rel; do
    case "$rel" in
      *.sh|*/bin/*) mode=755 ;; */mcp.json) mode=600 ;; *) mode=644 ;;
    esac
    printf '%s\t%s\t%s\n' "$HOME/$rel" "$out/$rel" "$mode" >> "$list"
  done
  mkdir -p "$out/.blocks"
  local n=0 co d
  # .envrc block in every company folder
  for co in $(jq -r '.companies | keys[]' "$out/.config/company-isolation/manifest.json"); do
    for d in $(jq -r --arg c "$co" '.companies[$c].envrc_dirs[]' "$out/.config/company-isolation/manifest.json"); do
      d="${d/#\~/$HOME}"
      if [ ! -d "$d" ]; then warn "$co: folder $d does not exist; skipping its .envrc"; continue; fi
      n=$((n+1))
      # direnv only checks the approval of the .envrc it loads, not files pulled in with
      # source_env/source_up/dotenv, so an agent could edit those without a new `direnv allow`.
      if [ -f "$d/.envrc" ] && awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1;next} skip&&$0==e{skip=0;next} !skip' "$d/.envrc" \
          | grep -Eq '^[[:space:]]*(source_env|source_env_if_exists|source_up|source_up_if_exists|dotenv|dotenv_if_exists|source|\.)[[:space:]]'; then
        warn "$d/.envrc loads another file (source_env/source_up/dotenv/source): replace it with explicit exports"
      fi
      with_block "$d/.envrc" "$out/.config/company-isolation/$co/envrc-block" > "$out/.blocks/envrc.$n"
      printf '%s\t%s\t%s\n' "$d/.envrc" "$out/.blocks/envrc.$n" 644 >> "$list"
    done
  done
  with_block "$HOME/.gitconfig" "$out/.config/company-isolation/gitconfig-block" > "$out/.blocks/gitconfig"
  printf '%s\t%s\t%s\n' "$HOME/.gitconfig" "$out/.blocks/gitconfig" 644 >> "$list"
  with_block "$HOME/.zshrc" "$out/.config/company-isolation/zshrc-block" > "$out/.blocks/zshrc"
  printf '%s\t%s\t%s\n' "$HOME/.zshrc" "$out/.blocks/zshrc" 644 >> "$list"
}

cmd_install() {
  prereqs
  local out list; out="$(mktemp -d)"; list="$out.list"
  CI_TMP="$out"; trap 'rm -rf "${CI_TMP:-/nonexistent}" "${CI_TMP:-/nonexistent}.list"' EXIT
  generate "$out" >/dev/null
  plan_list "$out" "$list"
  local changed=0 target new mode
  while IFS="$(printf '\t')" read -r target new mode; do
    if [ -f "$target" ] && cmp -s "$target" "$new"; then continue; fi
    changed=$((changed+1))
    if [ -f "$target" ]; then say "~ $target"; else say "+ $target"; fi
    if [ "$APPLY" != 1 ]; then
      diff -u "$target" "$new" 2>/dev/null | tail -n +3 | redact | sed 's/^/    /' || true
      [ -f "$target" ] || sed 's/^/    +/' "$new" | head -40
    fi
  done < "$list"
  local co kf
  for co in $(jq -r '.companies | keys[]' "$out/.config/company-isolation/manifest.json"); do
    [ -d "$HOME/.company-env/$co" ] || say "+ mkdir -m 700 ~/.company-env/$co"
    # an old wrapper folder would stay on PATH after kubectl_readonly is removed from the config
    if [ -d "$APPDIR/$co/bin" ] && [ ! -d "$out/.config/company-isolation/$co/bin" ]; then
      warn "$co: kubectl_readonly is off but $APPDIR/$co/bin still exists; remove it (rm -r) to take kubectl-ro off PATH"
    fi
    kf="$(jq -r --arg c "$co" '.companies[$c].kubectl_readonly.kubeconfig // empty' "$out/.config/company-isolation/manifest.json")"
    if [ -n "$kf" ] && [ ! -f "$HOME/.company-env/$co/$kf" ]; then
      warn "$co: kubectl-ro needs ~/.company-env/$co/$kf (docs/legacy/kubectl-read-only.md)"
    fi
  done
  if [ "$APPLY" != 1 ]; then
    say ""; say "$changed file(s) would change. Nothing was written. Run again with APPLY=1 to apply."
    return
  fi
  [ "$changed" -gt 0 ] || { say "already up to date"; }
  local ts; ts="$(date +%Y%m%d-%H%M%S)"
  local bdir="$STATE/$ts"
  local i=0
  while IFS="$(printf '\t')" read -r target new mode; do
    if [ -f "$target" ] && cmp -s "$target" "$new"; then continue; fi
    i=$((i+1))
    # backup folder only when something changes (an empty one would break `rollback`)
    [ -d "$bdir/files" ] || { mkdir -p "$bdir/files"; chmod 700 "$APPDIR/state" "$STATE" "$bdir"; }
    if [ -f "$target" ]; then
      cp -p "$target" "$bdir/files/$i"
      printf '%s\t%s\n' "$target" "$i" >> "$bdir/manifest.tsv"
    else
      printf '%s\t%s\n' "$target" "absent" >> "$bdir/manifest.tsv"
    fi
    mkdir -p "$(dirname "$target")"
    cp "$new" "$target.ci-tmp" && chmod "$mode" "$target.ci-tmp" && mv "$target.ci-tmp" "$target"
  done < "$list"
  for co in $(jq -r '.companies | keys[]' "$out/.config/company-isolation/manifest.json"); do
    mkdir -p "$HOME/.company-env/$co"; chmod 700 "$HOME/.company-env" "$HOME/.company-env/$co"
    for d in $(jq -r --arg c "$co" '.companies[$c].cli_dirs[]' "$out/.config/company-isolation/manifest.json"); do
      d="${d/#\~/$HOME}"; mkdir -p "$d"; chmod 700 "$d"
    done
    for f in $(jq -r --arg c "$co" '.companies[$c].token_files[]' "$out/.config/company-isolation/manifest.json"); do
      [ -s "$HOME/.company-env/$co/$f" ] || warn "$co: put the token in ~/.company-env/$co/$f (chmod 600)"
    done
  done
  if command -v direnv >/dev/null 2>&1; then
    grep '/\.envrc	' "$list" | cut -f1 | while read -r e; do direnv allow "$e" >/dev/null 2>&1 || warn "direnv allow failed: $e"; done
  fi
  if [ "$i" -gt 0 ]; then
    say "applied ($i file(s)). Backup: $bdir"
    say "rollback: APPLY=1 $0 rollback $ts"
  fi
  say "open a new terminal (or: exec zsh), cd into a company folder and run: scripts/verify.sh"
}

cmd_rollback() {
  local ts="${1:-}"
  [ -d "$STATE" ] || die "no backups in $STATE"
  [ -n "$ts" ] || ts="$(find "$STATE" -mindepth 1 -maxdepth 1 -type d ! -name '*.rolled-back' -exec basename {} \; | sort | tail -1)"
  local bdir="$STATE/$ts"
  [ -f "$bdir/manifest.tsv" ] || die "no manifest in $bdir"
  local target ref
  while IFS="$(printf '\t')" read -r target ref; do
    if [ "$ref" = absent ]; then
      if [ "$APPLY" = 1 ]; then rm -f "$target"; fi
      say "- remove $target"
    else
      if [ "$APPLY" = 1 ]; then cp -p "$bdir/files/$ref" "$target"; fi
      say "< restore $target"
    fi
  done < "$bdir/manifest.tsv"
  if [ "$APPLY" = 1 ]; then
    mv "$bdir" "$bdir.rolled-back"
    say "rolled back $ts (token files in ~/.company-env were not touched)"
  else
    say "dry run. Run with APPLY=1 to roll back $ts"
  fi
}

cmd_status() {
  say "config: $CONFIG"
  for f in "$HOME/.zshrc" "$HOME/.gitconfig"; do
    if grep -qF "$BEGIN" "$f" 2>/dev/null; then say "  managed block: $f"; else say "  no block: $f"; fi
  done
  [ -f "$APPDIR/manifest.json" ] || { say "not installed"; return; }
  local co f
  for co in $(jq -r '.companies | keys[]' "$APPDIR/manifest.json"); do
    say "$co:"
    for f in $(jq -r --arg c "$co" '.companies[$c].token_files[]' "$APPDIR/manifest.json"); do
      if [ -s "$HOME/.company-env/$co/$f" ]; then say "  token file $f: present"; else say "  token file $f: MISSING"; fi
    done
  done
  find "$STATE" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; 2>/dev/null | sort | sed 's/^/  backup: /' || true
}

case "${1:-install}" in
  install|plan|apply) [ "${1:-}" = apply ] && APPLY=1; cmd_install ;;
  rollback) shift; cmd_rollback "${1:-}" ;;
  generate) [ -n "${2:-}" ] || die "usage: $0 generate DIR"; generate "$2" ;;
  status) cmd_status ;;
  -h|--help|help) sed -n '2,12p' "$0" ;;
  *) die "unknown command $1 (try --help)" ;;
esac
