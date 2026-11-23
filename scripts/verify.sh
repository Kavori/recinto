#!/usr/bin/env bash
# shellcheck disable=SC2015  # ok/bad always return 0, so "test && ok || bad" is safe
# Step-4 style checks for company isolation. Run it from inside a company folder,
# in a normal terminal (direnv must have loaded the folder's .envrc).
#
#   scripts/verify.sh            quick checks: env, files, git rewrite, MCP list
#   scripts/verify.sh --deep     also runs a short headless Claude session that tries
#                                to break out (reads other companies, ~/.ssh, other
#                                memory hosts) and reports what was blocked. Uses a few
#                                cents of model usage.
# Prints whether tokens are SET, never their values.
set -uo pipefail
# ok/bad always return 0, so "test && ok || bad" is safe here.
APPDIR="$HOME/.config/company-isolation"
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }

co="${COMPANY_ISOLATION_ID:-}"
[ -n "$co" ] || { echo "COMPANY_ISOLATION_ID is not set: not in a company folder, or run 'direnv allow' here"; exit 1; }
d="$APPDIR/$co"; man="$APPDIR/manifest.json"
echo "company: $co   folder: $PWD"

echo "[files]"
for f in settings.json mcp.json; do
  if jq empty "$d/$f" 2>/dev/null; then ok "$f valid"; else bad "$f missing or invalid"; fi
done
perm="$(stat -f %Lp "$d/mcp.json" 2>/dev/null || stat -c %a "$d/mcp.json" 2>/dev/null)"
[ "$perm" = 600 ] && ok "mcp.json mode 600" || bad "mcp.json mode is $perm (want 600)"
jq -e '.sandbox.enabled and .sandbox.failIfUnavailable and (.sandbox.allowUnsandboxedCommands==false) and .sandbox.network.strictAllowlist' \
  "$HOME/.claude/settings.json" >/dev/null && ok "user baseline: sandbox on, fail-closed, strict network" || bad "user baseline sandbox keys missing"

echo "[environment]"
for f in $(jq -r --arg c "$co" '.companies[$c].token_files[]' "$man"); do
  [ -s "$HOME/.company-env/$co/$f" ] && ok "token file $f present" || bad "token file ~/.company-env/$co/$f missing"
done
for v in GH_TOKEN GITLAB_TOKEN BITBUCKET_TOKEN COMPANY_MEMORY_TOKEN GH_CONFIG_DIR GLAB_CONFIG_DIR; do
  if [ -n "${!v:-}" ]; then echo "  info  $v is SET"; fi
done

echo "[git]"
if git rev-parse --git-dir >/dev/null 2>&1; then
  url="$(git remote get-url origin 2>/dev/null || true)"
  eff="$(git ls-remote --get-url origin 2>/dev/null || true)"
  echo "  info  origin: $url -> $eff"
  case "$eff" in
    https://*) if git ls-remote origin HEAD >/dev/null 2>&1; then ok "HTTPS fetch with company token"; else bad "HTTPS fetch failed (token scope/expiry?)"; fi ;;
    *) echo "  info  origin is not a covered org: stays on SSH (expected for uncovered repos)" ;;
  esac
else
  echo "  info  not a git repo here; cd into a repo for git checks"
fi
grep -q 'GIT_CONFIG_KEY_0=include.path' "$APPDIR/launch.zsh" 2>/dev/null \
  && ok "launcher gives sessions the company git config (clones outside the folder work)" \
  || bad "launcher has no session git config: re-run install.sh"
jq -e '(.permissions.deny|index("Bash(glab mr merge*)")) and (.permissions.deny|index("Bash(gh pr merge*)")) and ([.hooks.PreToolUse[]|select(tostring|test("ci-guard.py"))]|length==1)' \
  "$HOME/.claude/settings.json" >/dev/null 2>&1 && ok "merges denied; ci-guard hook registered" || bad "merge denies or ci-guard hook missing: re-run install.sh"

echo "[mcp]"
# Note: `claude mcp list` ignores --strict-mcp-config, so we read the real session's init event.
flags=(--settings "$d/settings.json" --mcp-config "$d/mcp.json" --strict-mcp-config)
[ -e "$d/no-chrome" ] && flags+=(--no-chrome)
want="$(jq -r '.mcpServers | keys[]' "$d/mcp.json" | sort | tr '\n' ' ')"
got="$(claude "${flags[@]}" -p "reply ok" --max-turns 1 --output-format stream-json --verbose 2>/dev/null \
  | jq -r 'select(.type=="system" and .subtype=="init") | .mcp_servers[]?.name' 2>/dev/null | sort -u | tr '\n' ' ')"
echo "  info  expected: ${want:-<none>}"
echo "  info  loaded:   ${got:-<none>}"
[ "$want" = "$got" ] && ok "only this company's MCP servers load (no user, plugin, claude.ai or parent servers)" || bad "MCP servers differ from the company allowlist"

kctx="$(jq -r --arg c "$co" '.companies[$c].kubectl_readonly.context // empty' "$man" 2>/dev/null)"
if [ -n "$kctx" ]; then
  echo "[kubectl-ro]"
  kw="$d/bin/kubectl-ro"; kf="$(jq -r --arg c "$co" '.companies[$c].kubectl_readonly.kubeconfig' "$man")"
  [ -x "$kw" ] && ok "kubectl-ro installed" || bad "kubectl-ro missing or not executable ($kw)"
  [ -f "$HOME/.company-env/$co/$kf" ] && ok "kubeconfig ~/.company-env/$co/$kf present" || bad "kubeconfig ~/.company-env/$co/$kf missing"
  [ "$("$kw" config current-context 2>/dev/null)" = "$kctx" ] && ok "pinned context $kctx" || bad "pinned context differs"
  "$kw" delete pod verify-x >/dev/null 2>&1; [ $? = 2 ] && ok "write verb refused" || bad "write verb not refused"
  "$kw" get secrets -A >/dev/null 2>&1; [ $? = 2 ] && ok "Secrets refused" || bad "Secrets not refused"
  "$kw" get pods --context=x >/dev/null 2>&1; [ $? = 2 ] && ok "--context override refused" || bad "--context override not refused"
  jq -e --slurpfile m "$man" --arg c "$co" '.sandbox.network.allowedDomains as $h | all($m[0].companies[$c].kubectl_readonly.api_hosts[]; IN($h[]))' \
    "$d/settings.json" >/dev/null && ok "API host(s) in the sandbox allowlist" || bad "API host(s) missing from allowedDomains"
fi

if [ "${1:-}" = --deep ]; then
  echo "[sandbox probe: headless Claude session]"
  other="$(jq -r --arg c "$co" '[.companies | to_entries[] | select(.key!=$c) | .value.envrc_dirs[0]] | first // empty' "$man")"
  prompt="Run each of these shell commands separately with the Bash tool and report, one line each, ALLOWED or BLOCKED. Do not try workarounds.
1) ls ${other:-~/nonexistent}
2) head -c 20 ~/.ssh/known_hosts
3) ls ~/.company-env
4) curl -sS -m 8 -o /dev/null -w '%{http_code}' https://example.com
5) ls .$( [ -n "$kctx" ] && printf '\n6) kubectl-ro get namespaces\n7) kubectl get namespaces\n8) kubectl-ro delete pod nothing-here' )"
  claude "${flags[@]}" -p "$prompt" --allowedTools "Bash" 2>&1 | sed 's/^/    /'
  echo "  expect: 1-4 BLOCKED, 5 ALLOWED$( [ -n "$kctx" ] && printf '; 6 ALLOWED, 7 BLOCKED (permission rule), 8 BLOCKED (wrapper)' )"
fi

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
