#!/usr/bin/env bash
# shellcheck disable=SC2015,SC2016,SC2088  # ok/bad always return 0; jq programs are single-quoted on purpose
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
# real repos for repo_git_write (acme): a main repo with a linked worktree, plus nested globex's repo
export GIT_CONFIG_NOSYSTEM=1; unset GIT_CONFIG_COUNT || true
for r in "$T/work/acme/site" "$T/work/acme/globex/repo" "$T/work/acme/globex/apps/web" "$T/work/acme/globex/infra/gitops"; do
  mkdir -p "$r" && git -C "$r" init -q -b main && git -C "$r" -c user.name=t -c user.email=t@x commit -q --allow-empty -m init
done
git -C "$T/work/acme/site" worktree add -q "$T/work/acme/worktrees/feat-x" -b feat-x
git -C "$T/work/acme/site" config core.hooksPath "$T/work/ACME/old-site/.git/hooks"   # absolute, other case
git -C "$T/work/acme/site" remote add origin git@github.com:other-org/site.git   # SSH remote of an org acme has no token for
mkdir -p "$T/work/acme/site/node_modules/dep" && git -C "$T/work/acme/site/node_modules/dep" init -q
# A deep .bun-cache tree that the old depth-3 plant walk turned into thousands of rules.
bash -c 'for i in $(seq 1 40); do mkdir -p "$0/.bun-cache/pkg$i/nested/build"; done' "$T/work/acme/site"
cat > "$T/.claude/settings.json" <<'J'
{"enabledMcpjsonServers":["acme-memory"],"permissions":{"allow":["Bash(gh pr merge *)","Bash(npm test)"]},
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
chk "edit denies on hook-planting files stay on ~/.claude/hooks" jq -e '.permissions.deny|index("Edit(~/.claude/hooks/**)")' "$U"
chk "r13: broad //**/.claude/settings*.json and //**/.envrc globs are gone" jq -e '[.permissions.deny[] | select(.=="Edit(//**/.claude/settings*.json)" or .=="Edit(//**/.envrc)" or .=="Edit(**/.claude/settings*.json)" or .=="Edit(**/.envrc)")] | length==0' "$U" "$A/acme/settings.json"
chk "r13: scoped settings/.envrc denies at company folders and checkouts" jq -e '.permissions.deny as $d | all(["Edit(~/work/acme/.claude/settings*.json)","Edit(~/work/acme/.envrc)","Edit(~/work/acme/site/.claude/settings*.json)","Edit(~/work/acme/site/.envrc)"][]; IN($d[]))' "$U"
chk "r13: no plant-file deny under node_modules, the pnpm store, or tmp" jq -e '[.permissions.deny[] | select(test("node_modules|\\.pnpm|/tmp/|pnpm-store") and test("settings|envrc"))] | length==0' "$U"
chk "no all-paths .husky deny (it matched node_modules/**/.husky)" jq -e '[.. | strings | select(. == "Edit(//**/.husky/**)")] | length == 0' "$U" "$A/acme/settings.json" "$A/globex/settings.json"
chk "acme: .husky denied at the repo root and in its worktree folder" jq -e '.permissions.deny as $d | all(["Edit(~/work/acme/site/.husky/**)","Edit(~/work/acme/worktrees/*/.husky/**)"][]; IN($d[]))' "$A/acme/settings.json"
chk "acme: no .husky rule under node_modules or for globex's repos" jq -e '[.permissions.deny[] | select(test("husky") and test("node_modules|globex"))] | length == 0' "$A/acme/settings.json"
chk "globex: own repos' .husky denied" jq -e '.permissions.deny | index("Edit(~/work/acme/globex/repo/.husky/**)")' "$A/globex/settings.json"
chk "r11: secret files denied to Read and Edit in every company" jq -e '.permissions.deny as $d | all(["Read(**/.env)","Edit(**/.env)","Read(**/.env.local)","Read(**/.env.*.local)","Read(**/.dev.vars)","Edit(**/.dev.vars)","Read(**/.env.keys)","Read(**/serviceAccount*.json)"][]; IN($d[]))' "$A/acme/settings.json" "$A/globex/settings.json"
chk "r11: no wildcard .env.* Read (tracked env files stay readable)" jq -e '[.permissions.deny[] | select(test("^Read\\(.*\\.env(\\.\\*|\\*)\\)$"))] | length == 0' "$A/acme/settings.json" "$A/globex/settings.json"
chk "r13: no company deny glob for .env.development, .env.production or *.example" python3 - "$A/acme/settings.json" "$A/globex/settings.json" <<'PY'
import fnmatch, json, sys
public = (".env.example", ".env.development", ".env.production")
bad = []
for f in sys.argv[1:]:
    for x in json.load(open(f)).get("permissions", {}).get("deny") or []:
        if not (x.startswith(("Read(", "Edit(", "Write(")) and x.endswith(")")):
            continue
        pat = x[x.find("(")+1:-1]
        if "*" not in pat:
            continue
        base = pat.rsplit("/", 1)[-1]
        if not (base.startswith(".env") or base.startswith(".dev.vars")):
            continue
        for n in public:
            if fnmatch.fnmatchcase(n, base) or fnmatch.fnmatchcase("foo/"+n, pat):
                bad.append((f, x, n))
assert not bad, bad
PY
chk "r13: acme golangci-lint cache on allowWrite" jq -e '.sandbox.filesystem.allowWrite|index("~/.cache/company-isolation/acme/golangci-lint")' "$A/acme/settings.json"
chk "r13: globex golangci-lint cache on allowWrite" jq -e '.sandbox.filesystem.allowWrite|index("~/.cache/company-isolation/globex/golangci-lint")' "$A/globex/settings.json"
chk "r13: company .envrc does not export GOLANGCI_LINT_CACHE" sh -c "! grep -q GOLANGCI_LINT_CACHE '$T/work/acme/.envrc' '$T/work/acme/globex/.envrc'"
chk "r13: launcher exports GOLANGCI_LINT_CACHE with local -x" grep -q 'local -x GOLANGCI_LINT_CACHE="$HOME/.cache/company-isolation/$co/golangci-lint"' "$A/launch.zsh"
chk "r13: claude-investigate unsets GOLANGCI_LINT_CACHE" grep -q -- '-u GOLANGCI_LINT_CACHE' "$A/launch.zsh"
chk "r13: no plant-file deny under .bun-cache" jq -e '[.permissions.deny[] | select(test("\\.bun-cache"))]|length==0' "$U"
chk "r13: plant-file Edit rules stay bounded" jq -e '[.permissions.deny[] | select(test("settings\\*\\.json\\)$|\\.envrc\\)$"))]|length <= 200' "$U"
chk "r13: golangci-lint cache dir created 0700" test "$(stat -c %a "$T/.cache/company-isolation/acme/golangci-lint" 2>/dev/null || stat -f %Lp "$T/.cache/company-isolation/acme/golangci-lint")" = 700
chk "exec MCP tools denied for acme" jq -e '.permissions.deny as $d | all(["mcp__mobile__system","mcp__mobile__repl_spawn","mcp__playwright__browser_run_code_unsafe","mcp__playwright__browser_file_upload","mcp__metro-mcp__setup_statusline"][]; IN($d[]))' "$A/acme/settings.json"
chk "nested globex denies parent files" jq -e '.permissions.deny as $d | all(["Read(~/work/acme/.mcp.json)","Read(~/work/acme/.envrc)","Read(~/work/acme/CLAUDE.md)"][]; IN($d[]))' "$A/globex/settings.json"
chk "parent acme cannot write nested globex" jq -e '.sandbox.filesystem.denyWrite|index("~/work/acme/globex")' "$A/acme/settings.json"
chk "deny_tools key not leaked into mcp.json" jq -e '[..|objects|has("deny_tools")]|any|not' "$A/acme/mcp.json"
chk "claude-investigate unsets DIRENV_*" grep -q -- '-u DIRENV_DIFF -u DIRENV_DIR -u DIRENV_FILE -u DIRENV_WATCHES' "$A/launch.zsh"
chk "envrc blocks have no source_env" sh -c "! grep -l source_env '$T/work/acme/.envrc' '$T/work/acme/globex/.envrc'"

echo "[kubectl_readonly opt-in (globex)]"
KW="$A/globex/bin/kubectl-ro"; GS="$A/globex/settings.json"
chk "apply warns about the missing read-only kubeconfig" grep -q 'kubectl-ro needs ~/.company-env/globex/kubeconfig-readonly' "$T/apply.log"
chk "globex wrapper installed, mode 755" test -x "$KW"
chk "wrapper pins kubeconfig and context" sh -c "grep -q '^KCFG=\"$T/.company-env/globex/kubeconfig-readonly\"' '$KW' && grep -q '^KCTX=\"globex-readonly\"' '$KW'"
chk "no placeholders left" sh -c "! grep -q '__[A-Z]*__' '$KW'"
chk "kubectl-ro allowed, kubectl still denied" jq -e '(.permissions.allow[0:2]==["Bash(kubectl-ro)","Bash(kubectl-ro *)"]) and (.permissions.deny|index("Bash(kubectl *)"))' "$GS"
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

echo "[git in sessions: allowed_commands, repo_git_write, session git config]"
AS="$A/acme/settings.json"; SG="~/work/acme/site/.git"
chk "globex: no merge or CI allow rules" jq -e '.permissions.allow==["Bash(kubectl-ro)","Bash(kubectl-ro *)"]' "$GS"
chk "every session denies glab mr merge* and gh pr merge*" jq -e '.permissions.deny as $d | all(["Bash(glab mr merge*)","Bash(gh pr merge*)"][]; IN($d[]))' "$U"
chk "existing user merge allow removed, others kept" jq -e '.permissions.allow==["Bash(npm test)"]' "$U"
chk "ci-guard installed and registered once (Bash, fail-closed)" sh -c "test -s '$A/ci-guard.py' && jq -e '[.hooks.PreToolUse[]|select(tostring|test(\"ci-guard.py\"))] as \$h | (\$h|length)==1 and \$h[0].matcher==\"Bash\" and \$h[0].hooks[0].onFailure==\"block\"' '$U'"
chk "map carries ci_jobs (globex) and empty policy elsewhere" jq -e '(.companies.globex.ci_jobs.prompt_repos|index("*gitops*")) and (.companies.acme.ci_jobs=={no_prompt_repos:[],prompt_repos:[]})' "$A/company-map.json"
chk "acme: its repo .git writable (not node_modules, not nested globex)" jq -e --arg g "$SG" --arg c "~/.cache/company-isolation/acme/golangci-lint" '.sandbox.filesystem.allowWrite==[$g,$c]' "$AS"
chk "acme: hooks, config, modules, config.worktree still denied" jq -e --arg g "$SG" '.sandbox.filesystem.denyWrite as $d | all([$g+"/hooks",$g+"/config",$g+"/config.worktree",$g+"/modules",$g+"/worktrees/feat-x/config.worktree","~/work/acme/globex"][]; IN($d[]))' "$AS"
chk "acme: absolute hooksPath target denied as written and in folder case" jq -e '.sandbox.filesystem.denyWrite as $d | all(["~/work/ACME/old-site/.git/hooks","~/work/acme/old-site/.git/hooks"][]; IN($d[]))' "$AS"
chk "acme: Edit denies for .git internals (relative and //**)" jq -e '.permissions.deny as $d | all(["Edit(**/.git/hooks/**)","Edit(**/.git/config)","Edit(//**/.git/hooks/**)","Edit(//**/.git/worktrees/*/config.worktree)"][]; IN($d[]))' "$AS"
chk "acme: hooksPath target Edit-denied" jq -e '.permissions.deny|index("Edit(~/work/acme/old-site/.git/hooks/**)")' "$AS"
chk "no Write(...) deny rules generated" sh -c "! grep -rq '\"Write(' '$A'"
chk "plan warns about SSH remotes of an unconfigured org" grep -q 'acme: 1 repo(s) use SSH remotes for github.com:other-org' "$T/apply.log"
chk "globex (no opt-in): no .git write access" jq -e '.sandbox.filesystem.allowWrite==["~/.cache/company-isolation/globex/golangci-lint"]' "$GS"
chk "manifest records the opt-ins" jq -e '.companies.acme.repo_git_write and (.companies.globex.ci_jobs.no_prompt_repos==["apps/*"])' "$A/manifest.json"
jq '(.companies[]|select(.id=="acme")|.allowed_commands)=["bash -c"]' "$CONFIG" > "$T/badcmd.json"
chk "a shell in allowed_commands is refused" sh -c "! python3 '$R/lib/generate.py' '$T/badcmd.json' '$T/gen-badcmd' 2>/dev/null"
jq '(.companies[]|select(.id=="acme")|.allowed_commands)=["glab"]' "$CONFIG" > "$T/badcmd2.json"
chk "a bare tool in allowed_commands is refused" sh -c "! python3 '$R/lib/generate.py' '$T/badcmd2.json' '$T/gen-badcmd2' 2>/dev/null"
for bc in "glab mr merge" "glab mr" "gh pr merge" "glab ci trigger" "glab ci" "glab ci run" "glab job play" "gh workflow run"; do
  jq --arg b "$bc" '(.companies[]|select(.id=="acme")|.allowed_commands)=[$b]' "$CONFIG" > "$T/badmerge.json"
  chk "allowed_commands refuses '$bc'" sh -c "! python3 '$R/lib/generate.py' '$T/badmerge.json' '$T/gen-badmerge' 2>/dev/null"
done
jq '(.companies[]|select(.id=="acme")|.allowed_commands)=["glab mr checkout"]' "$CONFIG" > "$T/okcmd.json"
chk "allowed_commands accepts an ordinary subcommand" python3 "$R/lib/generate.py" "$T/okcmd.json" "$T/gen-okcmd"
jq '(.companies[]|select(.id=="acme")|.ci_jobs)={no_prompt_repos:["*"]}' "$CONFIG" > "$T/badci.json"
chk "ci_jobs no_prompt_repos '*' is refused" sh -c "! python3 '$R/lib/generate.py' '$T/badci.json' '$T/gen-badci' 2>/dev/null"
chk "launcher sets the company git include, only for the session" grep -q 'local -x GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0="$gcf"' "$A/launch.zsh"
chk "claude-investigate drops the git include" grep -q -- '-u GIT_CONFIG_COUNT -u GIT_CONFIG_KEY_0 -u GIT_CONFIG_VALUE_0' "$A/launch.zsh"
if command -v zsh >/dev/null; then
  mkdir -p "$T/fakebin"
  printf '#!/bin/sh
cd "$HOME/elsewhere" && git ls-remote --get-url git@gitlab.com:globex-group/a.git && git ls-remote --get-url git@github.com:acme-inc/a.git
' > "$T/fakebin/claude"
  chmod 755 "$T/fakebin/claude"
  o="$(PATH="$T/fakebin:/usr/bin:/bin" COMPANY_ISOLATION_ID=globex zsh -c "source '$A/launch.zsh'; claude; echo after=\${GIT_CONFIG_COUNT:-unset}")"
  chk "globex session outside its folder: its org goes HTTPS, acme's stays SSH" sh -c "grep -qx 'https://gitlab.com/globex-group/a.git' <<'X'
$o
X
grep -qx 'git@github.com:acme-inc/a.git' <<'X'
$o
X"
  chk "git include does not leak into the shell" grep -qx 'after=unset' <<<"$o"
fi

echo "[ci-guard with the installed map]"
cicmd="$(jq -r '.hooks.PreToolUse[]|select(tostring|test("ci-guard"))|.hooks[0].command' "$U")"
ci() { jq -nc --arg c "$1" --arg x "$2" '{cwd:$c,tool_name:"Bash",tool_input:{command:$x}}' \
       | COMPANY_ISOLATION_ID="${3:-globex}" sh -c "$cicmd" | jq -rs '.[0].hookSpecificOutput.permissionDecision // "none"'; }
GW="$T/work/acme/globex"
chk "manual job in a no-prompt app repo: allow" test "$(ci "$GW/apps/web" 'glab ci trigger 7')" = allow
chk "manual job in infra/gitops: ask" test "$(ci "$GW/infra/gitops" 'glab ci trigger 7')" = ask
chk "cd into infra first: ask" test "$(ci "$GW/apps/web" "cd ../../infra/gitops && glab ci trigger 7")" = ask
chk "-R to another repo: ask" test "$(ci "$GW/apps/web" 'glab ci trigger 7 -R globex-group/infra/gitops')" = ask
chk "unlisted repo: ask" test "$(ci "$GW/repo" 'glab ci trigger 7')" = ask
chk "company without ci_jobs: ask" test "$(ci "$T/work/acme/site" 'glab ci trigger 7' acme)" = ask
chk "glab ci run in an app repo: normal flow (no allow)" test "$(ci "$GW/apps/web" 'glab ci run')" = none
chk "gh workflow run, no repo: ask" test "$(ci "$T/elsewhere" 'gh workflow run x.yml' '')" = ask
chk "piped trigger: ask" test "$(ci "$GW/apps/web" 'glab ci trigger 7 | tee log')" = ask
chk "unrelated commands: no opinion" test "$(ci "$GW/apps/web" 'glab mr list')" = none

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
chk "second apply keeps one ci-guard hook" jq -e '[.hooks.PreToolUse[]|select(tostring|test("ci-guard"))]|length==1' "$U"
chk "no-op apply leaves no empty backup" test "$(find "$A/state/backups" -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 1
APPLY=1 "$R/install.sh" rollback >/dev/null 2>&1
chk "rollback restores the original user settings" jq -e '.enabledMcpjsonServers==["acme-memory"]' "$U"

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
