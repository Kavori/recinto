#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2016  # ok/bad always return 0; jq programs are single-quoted on purpose
# End-to-end test of install.sh in a throwaway HOME (no real files touched, no tokens needed).
#   tests/fake-home.sh
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T" SKIP_PREREQS=1 CONFIG="$T/.config/company-isolation/companies.json"
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }
chk() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }

mkdir -p "$T/.config/company-isolation" "$T/.claude" "$T/work/acme/globex/repo" "$T/work/acme/site" \
         "$T/work/initech/repo" "$T/work/personal" "$T/orca/workspaces/acme-api" "$T/elsewhere"
cp "$R/examples/companies.example.json" "$CONFIG"
: > "$T/work/acme/.mcp.json"; : > "$T/work/acme/CLAUDE.md"
printf 'source_env ../shared/.envrc\n' > "$T/orca/workspaces/acme-api/.envrc"
cat > "$T/.claude/settings.json" <<'J'
{"enabledMcpjsonServers":["acme-memory"],
 "hooks":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"other-hook"}]},
   {"matcher":"Bash","hooks":[{"type":"command","command":"python3 /old/company-guard.py"}]}]}}
J

echo "[plan]"
plan="$("$R/install.sh" 2>&1)"
chk "plan writes nothing" test ! -e "$T/.config/company-isolation/manifest.json"
chk "plan warns about source_env" grep -q 'acme-api/.envrc loads another file' <<<"$plan"

echo "[apply]"
APPLY=1 "$R/install.sh" >"$T/apply.log" 2>&1 || { cat "$T/apply.log"; bad "install failed"; }
A="$T/.config/company-isolation"; U="$T/.claude/settings.json"
chk "guard and map installed" test -s "$A/company-guard.py" -a -s "$A/company-map.json"
chk "enabledMcpjsonServers removed" jq -e 'has("enabledMcpjsonServers")|not' "$U"
chk "one guard hook, fail-closed, other hooks kept" jq -e '[.hooks.PreToolUse[]|select(tostring|test("company-guard"))] as $g
  | ($g|length)==1 and $g[0].hooks[0].onFailure=="block" and ([.hooks.PreToolUse[]|select(tostring|test("other-hook"))]|length)==1' "$U"
chk "sandbox denyRead covers Claude state" jq -e '.sandbox.filesystem.denyRead as $d | all(["~/.claude.json","~/.claude.json.*","~/.claude/backups","~/.claude/projects","~/.claude/history.jsonl"][]; IN($d[]))' "$U"
chk "file tools denied on Claude state" jq -e '.permissions.deny as $d | all(["Read(~/.claude.json)","Read(~/.claude.json.*)","Read(~/.claude/history.jsonl)","Read(~/.claude/projects/**/*.jsonl)","Read(~/.claude/backups/**)"][]; IN($d[]))' "$U"
chk "edit denies on hook-planting files" jq -e '.permissions.deny as $d | all(["Edit(//**/.claude/settings*.json)","Edit(//**/.envrc)","Edit(//**/.husky/**)","Edit(~/.claude/hooks/**)"][]; IN($d[]))' "$U"
chk "exec MCP tools denied for acme" jq -e '.permissions.deny as $d | all(["mcp__mobile__system","mcp__mobile__repl_spawn","mcp__playwright__browser_run_code_unsafe","mcp__playwright__browser_file_upload","mcp__metro-mcp__setup_statusline"][]; IN($d[]))' "$A/acme/settings.json"
chk "nested globex denies parent files" jq -e '.permissions.deny as $d | all(["Read(~/work/acme/.mcp.json)","Read(~/work/acme/.envrc)","Read(~/work/acme/CLAUDE.md)"][]; IN($d[]))' "$A/globex/settings.json"
chk "parent acme cannot write nested globex" jq -e '.sandbox.filesystem.denyWrite==["~/work/acme/globex"]' "$A/acme/settings.json"
chk "deny_tools key not leaked into mcp.json" jq -e '[..|objects|has("deny_tools")]|any|not' "$A/acme/mcp.json"
chk "claude-investigate unsets DIRENV_*" grep -q -- '-u DIRENV_DIFF -u DIRENV_DIR -u DIRENV_FILE -u DIRENV_WATCHES' "$A/launch.zsh"
chk "envrc blocks have no source_env" sh -c "! grep -l source_env '$T/work/acme/.envrc' '$T/work/acme/globex/.envrc'"

echo "[kubectl_readonly opt-in (globex)]"
KW="$A/globex/bin/kubectl-ro"; GS="$A/globex/settings.json"
chk "apply warns about the missing read-only kubeconfig" grep -q 'kubectl-ro needs ~/.company-env/globex/kubeconfig-readonly' "$T/apply.log"
chk "globex wrapper installed, mode 755" test -x "$KW"
chk "wrapper pins kubeconfig and context" sh -c "grep -q '^KCFG=\"$T/.company-env/globex/kubeconfig-readonly\"' '$KW' && grep -q '^KCTX=\"globex-readonly\"' '$KW'"
chk "no placeholders left" sh -c "! grep -q '__[A-Z]*__' '$KW'"
chk "kubectl-ro allowed, kubectl still denied" jq -e '(.permissions.allow==["Bash(kubectl-ro)","Bash(kubectl-ro *)"]) and (.permissions.deny|index("Bash(kubectl *)"))' "$GS"
chk "API host in the sandbox allowlist" jq -e '.sandbox.network.allowedDomains|index("k8s-api.globex.example")' "$GS"
chk "read-only kubeconfig readable, full one denied" jq -e '(.sandbox.filesystem.allowRead|index("~/.company-env/globex/kubeconfig-readonly")) and (.sandbox.filesystem.denyRead|index("~/.company-env/globex/kubeconfig")) and (.permissions.deny|index("Read(~/.company-env/globex/kubeconfig)"))' "$GS"
chk "companies without the opt-in get nothing" sh -c "test ! -e '$A/acme/bin' && jq -e '(.permissions.allow // [])|length==0' '$A/acme/settings.json'"
chk "launcher adds the company bin to PATH" grep -q 'env PATH="$d/bin:$PATH" claude' "$A/launch.zsh"
chk "generated files are write-denied in the sandbox" jq -e '.sandbox.filesystem.denyWrite|index("~/.config/company-isolation")' "$U"
chk "wrapper refuses a write verb" sh -c "'$KW' delete pod x; test \$? = 2"
chk "wrapper prints the pinned context" test "$("$KW" config current-context)" = globex-readonly
jq '(.companies[]|select(.id=="globex")|.kubectl_readonly.kubeconfig)="kubeconfig"' "$CONFIG" > "$T/full.json"
chk "full kubeconfig refused without accept_full_kubeconfig" sh -c "! python3 '$R/lib/generate.py' '$T/full.json' '$T/gen-full' 2>/dev/null"
jq '(.companies[]|select(.id=="globex")|.kubectl_readonly.api_hosts)=["https://x.example:443"]' "$CONFIG" > "$T/badhost.json"
chk "API host with scheme/port refused" sh -c "! python3 '$R/lib/generate.py' '$T/badhost.json' '$T/gen-bad' 2>/dev/null"

echo "[guard with the installed map]"
cmd="$(jq -r '.hooks.PreToolUse[]|select(tostring|test("company-guard"))|.hooks[0].command' "$U")"
g() { jq -nc --arg c "$1" --arg t "$2" --argjson i "$3" '{cwd:$c,tool_name:$t,tool_input:$i}' \
      | env -u COMPANY_ISOLATION_ID sh -c "$cmd" | jq -rs '.[0].hookSpecificOutput.permissionDecision // "pass"'; }
chk "unwrapped session in a company folder is blocked" test "$(g "$T/work/acme/site" Read '{"file_path":"x"}')" = deny
chk "plain session outside reading a company file is blocked" test "$(g "$T/elsewhere" Bash "{\"command\":\"cat $T/work/initech/repo/a\"}")" = deny
chk "plain session outside company folders works" test "$(g "$T/elsewhere" Bash '{"command":"ls ."}')" = pass

echo "[idempotent + rollback]"
APPLY=1 "$R/install.sh" >/dev/null 2>&1
chk "second apply keeps one guard hook" jq -e '[.hooks.PreToolUse[]|select(tostring|test("company-guard"))]|length==1' "$U"
chk "no-op apply leaves no empty backup" test "$(find "$A/state/backups" -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 1
APPLY=1 "$R/install.sh" rollback >/dev/null 2>&1
chk "rollback restores the original user settings" jq -e '.enabledMcpjsonServers==["acme-memory"]' "$U"

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
