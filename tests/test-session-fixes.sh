#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2015,SC2088  # literal $ and ~ in jq programs and hook commands; A && B || C on purpose
# Offline end-to-end test of session-fixes.py in a throwaway HOME laid out like the Mac:
# several companies, a nested company, worktrees, worktreeConfig, absolute hooksPath targets,
# an existing ci_jobs policy, and a company without a token. Touches nothing outside a temp folder.
#   tests/test-session-fixes.sh
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"; FX="$R/tests/fixtures/session-fixes"; S="$R/scripts/session-fixes.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }
chk() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }

mkdir -p "$T/real"; ln -s "$T/real" "$T/home"   # HOME behind a symlink, like /var -> /private/var on macOS
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GITLAB_TOKEN COMPANY_ISOLATION_ID CLAUDE_COMPANY_SETTINGS || true
P="$HOME/Documents/projects.nosync"; K="$P/acme"; C="$K/globex"; B="$K/initech"; CI="$P/umbrella"; PE="$P/personal"; HO="$P/hooli"
G="$HOME/.config/git/company"
mkdir -p "$HOME/.claude" "$G" "$HOME/elsewhere" "$HOME/orca/workspaces/sdk.js"
printf '[user]\n\tname = t\n\temail = t@example.com\n' > "$HOME/.gitconfig"
mkrepo() { mkdir -p "$1" && git -C "$1" init -q -b main && git -C "$1" commit -q --allow-empty -m init; }
for d in "$K" "$C" "$B" "$CI" "$PE" "$HO"; do mkdir -p "$d/.claude"; : > "$d/.mcp.json"; done
cp "$FX/globex.settings.json" "$C/.claude/settings.json"
for co in acme initech umbrella personal hooli; do echo '{"sandbox":{"network":{"allowedDomains":["github.com"]}}}' > "$T/$co.json"; done
cp "$T/acme.json" "$K/.claude/settings.json"; cp "$T/personal.json" "$PE/.claude/settings.json"; cp "$T/hooli.json" "$HO/.claude/settings.json"
jq '.sandbox.filesystem.denyWrite=["~/Documents/projects.nosync/acme/globex","~/Documents/projects.nosync/acme/initech"]' "$T/acme.json" > "$K/.claude/settings.json"
echo '{"sandbox":{"network":{"allowedDomains":["gitlab.com"]}},"permissions":{"allow":["Bash(glab mr merge 3)","Bash(npm test)"]}}' > "$CI/.claude/settings.json"
echo '{"sandbox":{"network":{"allowedDomains":["gitlab.com"]}}}' > "$B/.claude/settings.json"
jq '.hooks.PreToolUse=[{matcher:"Bash",hooks:[{type:"command",command:"python3 \"$HOME/.claude/hooks/company-guard.py\"",onFailure:"block"}]}]
    | .permissions.allow=["Bash(gh pr merge *)","Bash(npm test)"]' "$FX/user.settings.json" > "$HOME/.claude/settings.json"
cp "$FX/company-launch.zsh" "$HOME/.claude/company-launch.zsh"
cp "$FX/globex.gitconfig" "$FX/token-helper.sh" "$G/"; chmod 755 "$G/token-helper.sh"
sed 's/globex-group/umbrella-corp/g; s/globex/umbrella/g' "$FX/globex.gitconfig" > "$G/umbrella.gitconfig"
sed 's#gitlab.com/globex-group#github.com/Acme#g; s#gitlab.com:globex-group#github.com:Acme#g; s#gitlab.com"#github.com"#' "$FX/globex.gitconfig" > "$G/acme.gitconfig"
printf '# initech: token not set up yet\n' > "$G/initech.gitconfig"
# repos
mkrepo "$C/repos/backend/core"; mkrepo "$C/repos/infrastructure/gitops"
mkrepo "$K/tools/repos/cli"; mkrepo "$K/shop/repos/web"; mkrepo "$K/internal/repos/website"
git -C "$K/internal/repos/website" config core.hooksPath "$K/website/.git/hooks"
mkrepo "$B/repos/frontend/app"; mkrepo "$B/repos/infrastructure/stacks"
mkrepo "$CI/platform/repos/app"; mkrepo "$CI/platform/repos/sdk.js"; mkrepo "$CI/psc/repos/infra"; mkrepo "$CI/psc/repos/misc"
git -C "$CI/platform/repos/app" config core.hooksPath .husky
git -C "$CI/platform/repos/sdk.js" config extensions.worktreeConfig true
git -C "$CI/platform/repos/sdk.js" config core.hooksPath "$P/UMBRELLA/sdk/.git/hooks"
git -C "$CI/platform/repos/sdk.js" remote add origin https://gitlab.com/umbrella-corp/sdk.js.git
git -C "$CI/psc/repos/infra" remote add origin https://gitlab.com/umbrella-corp/psc/infra.git
git -C "$CI/platform/repos/sdk.js" worktree add -q "$HOME/orca/workspaces/sdk.js/w1" -b w1
git -C "$CI/platform/repos/sdk.js" worktree add -q "$CI/platform/worktrees/sdk/w2" -b w2
mkrepo "$PE/hobby/repos/backend-go"
git -C "$PE/hobby/repos/backend-go" config core.hooksPath "$PE/oldfolder/backend-go/.git/hooks"
mkrepo "$HO/client/repos/payments"; mkrepo "$HO/client/repos/payments/reference/example"
git -C "$C/repos/backend/core" config core.hooksPath "$P/globex/globex-old/.git/hooks"
mkdir -p "$CI/platform/repos/app/node_modules/dep"; git -C "$CI/platform/repos/app/node_modules/dep" init -q
mkdir -p "$CI/psc/repos/infra/.claude"
printf '{"permissions":{"deny":["Bash(glab mr merge*)","Edit(**/docs/ai/features/*/state.json)"]}}\n' > "$CI/psc/repos/infra/.claude/settings.json"
MAP="$HOME/.claude/company-map.json"
jq -n --arg P "$P" --arg H "$HOME" '{companies:{
  umbrella:{roots:[$P+"/umbrella",$H+"/orca/workspaces/sdk.js"],settings:($P+"/umbrella/.claude/settings.json")},
  hooli:{roots:[$P+"/hooli"],settings:($P+"/hooli/.claude/settings.json")},
  acme:{roots:[$P+"/acme"],settings:($P+"/acme/.claude/settings.json")},
  globex:{roots:[$P+"/acme/globex"],settings:($P+"/acme/globex/.claude/settings.json"),
    ci_jobs:{no_prompt_repos:["repos/backend/*"],prompt_repos:["repos/infrastructure/*","*gitops*"]}},
  initech:{roots:[$P+"/acme/initech"],settings:($P+"/acme/initech/.claude/settings.json")},
  personal:{roots:[$P+"/personal"],settings:($P+"/personal/.claude/settings.json")}}}' > "$MAP"
POL="$FX/ci-policy.json"
snap() { find "$HOME/.claude" "$P" -name 'settings.json' -path '*/.claude/*' -o -name 'company-map.json' -o -name 'company-launch.zsh' -o -name 'ci-guard.py' | sort | xargs cat 2>/dev/null | cksum; }
orig="$(snap)"
cfg() { jq -c "$2" "$1"; }

echo "[dry run]"
out="$(python3 "$S" --ci-policy "$POL" 2>&1)"; rc=$?
chk "dry run exits 0" test "$rc" = 0
chk "dry run writes nothing" test "$(snap)" = "$orig"
chk "dry run lists changes" grep -q 'change(s). Dry run only' <<<"$out"
chk "warns: initech gitconfig has no helper" grep -q 'initech: .*no credential helper' <<<"$out"
chk "warns: hooli has no company gitconfig" grep -q 'hooli: no company gitconfig' <<<"$out"
chk "warns: umbrella sdk.js hooksPath inside umbrella (case-folded)" grep -q 'umbrella: .*sdk.js: core.hookspath=.*UMBRELLA.*inside umbrella' <<<"$out"
chk "warns: globex core hooksPath outside every company folder" grep -q 'globex: .*outside every company folder' <<<"$out"
chk "reports repo-level state.json deny, leaves it" grep -q 'state.json' <<<"$out"

echo "[apply]"
out="$(APPLY=1 python3 "$S" --ci-policy "$POL" 2>&1)"; rc=$?
chk "apply exits 0" test "$rc" = 0
ts="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$out")"
chk "apply prints rollback ts" test -n "$ts"
chk "manifest written" test -s "$HOME/.claude/session-fixes/$ts.json"
U="$HOME/.claude/settings.json"
chk "user: merge denies" test "$(cfg "$U" '[.permissions.deny[]|select(.=="Bash(glab mr merge*)" or .=="Bash(gh pr merge*)")]|length')" = 2
chk "user: merge allow removed, other allow kept" test "$(cfg "$U" '.permissions.allow')" = '["Bash(npm test)"]'
chk "user: ci-guard hook once, onFailure block" test "$(cfg "$U" '[.hooks.PreToolUse[].hooks[]|select(.command|test("ci-guard.py"))|.onFailure]')" = '["block"]'
chk "user: company guard hook kept" test "$(cfg "$U" '[.hooks.PreToolUse[].hooks[]|select(.command|test("company-guard.py"))]|length')" = 1
chk "ci-guard.py installed 755" test -x "$HOME/.claude/hooks/ci-guard.py"
chk "map: globex ci_jobs kept as is" test "$(cfg "$MAP" '.companies.globex.ci_jobs.no_prompt_repos')" = '["repos/backend/*"]'
chk "map: umbrella ci_jobs set" test "$(cfg "$MAP" '.companies.umbrella.ci_jobs.prompt_repos|index("psc/repos/infra")')" != null
chk "map: initech ci_jobs set" test "$(cfg "$MAP" '.companies.initech.ci_jobs.no_prompt_repos[0]')" = '"repos/frontend/*"'
chk "map: acme, hooli, personal get no ci_jobs" test "$(cfg "$MAP" '[.companies.acme.ci_jobs,.companies.hooli.ci_jobs,.companies.personal.ci_jobs]')" = '[null,null,null]'
CS="$CI/.claude/settings.json"; KS="$K/.claude/settings.json"; PS="$PE/.claude/settings.json"; IS="$HO/.claude/settings.json"; BS="$B/.claude/settings.json"; CRS="$C/.claude/settings.json"
t='~/Documents/projects.nosync'
aw() { jq -e --arg p "$2" '.sandbox.filesystem.allowWrite|index($p)' "$1"; }
dw() { jq -e --arg p "$2" '.sandbox.filesystem.denyWrite|index($p)' "$1"; }
chk "umbrella: sdk.js .git writable" aw "$CS" "$t/umbrella/platform/repos/sdk.js/.git"
for x in hooks config config.worktree modules worktrees/w1/config.worktree worktrees/w2/config.worktree; do
  chk "umbrella: sdk.js .git/$x denied" dw "$CS" "$t/umbrella/platform/repos/sdk.js/.git/$x"; done
chk "umbrella: absolute hooksPath target denied (as written)" dw "$CS" "$t/UMBRELLA/sdk/.git/hooks"
chk "umbrella: absolute hooksPath target denied (folder case)" dw "$CS" "$t/umbrella/sdk/.git/hooks"
chk "umbrella: node_modules repo skipped" sh -c "! jq -e '.sandbox.filesystem.allowWrite[]|select(test(\"node_modules\"))' '$CS'"
chk "umbrella: merge allow removed, npm test kept" test "$(cfg "$CS" '.permissions.allow')" = '["Bash(npm test)"]'
chk "umbrella: network untouched" test "$(cfg "$CS" '.sandbox.network.allowedDomains')" = '["gitlab.com"]'
chk "acme: own repos writable (cli, web)" sh -c "jq -e '.sandbox.filesystem.allowWrite|index(\"$t/acme/tools/repos/cli/.git\") and index(\"$t/acme/shop/repos/web/.git\")' '$KS'"
chk "acme: nested globex/initech repos not added" sh -c "! jq -e '.sandbox.filesystem.allowWrite[]|select(test(\"globex|initech\"))' '$KS'"
chk "acme: nested company denies kept" dw "$KS" "$t/acme/globex"
chk "acme: website hooksPath target denied" dw "$KS" "$t/acme/website/.git/hooks"
chk "personal: hobby hooksPath target denied" dw "$PS" "$t/personal/oldfolder/backend-go/.git/hooks"
chk "hooli: nested reference repo also listed" aw "$IS" "$t/hooli/client/repos/payments/reference/example/.git"
chk "initech: own repos writable" aw "$BS" "$t/acme/initech/repos/infrastructure/stacks/.git"
chk "globex: repos writable, other settings kept" sh -c "jq -e '.sandbox.network.allowedDomains|index(\"gitlab.com\")' '$CRS' && jq -e '.sandbox.filesystem.allowWrite|index(\"$t/acme/globex/repos/backend/core/.git\")' '$CRS'"
chk "globex: outside-folder hooksPath not added" sh -c "! jq -e '.sandbox.filesystem.denyWrite[]|select(test(\"globex-old\"))' '$CRS'"
chk "repo-level state.json deny untouched" grep -q 'state.json' "$CI/psc/repos/infra/.claude/settings.json"
L="$HOME/.claude/company-launch.zsh"
chk "launcher: include block once" test "$(grep -c 'GIT_CONFIG_VALUE_0=' "$L")" = 1
chk "launcher: zsh -n" zsh -n "$L"
for f in "$U" "$MAP" "$CS" "$KS" "$PS" "$IS" "$BS" "$CRS"; do chk "valid JSON $(basename "$(dirname "$(dirname "$f")")")/$(basename "$f")" jq -e . "$f"; done

echo "[idempotent]"
out2="$(APPLY=1 python3 "$S" --ci-policy "$POL" 2>&1)"
chk "second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$out2"

echo "[launcher per company]"
mkdir -p "$HOME/bin"; printf '#!/bin/sh\nenv | grep -E "^GIT_CONFIG_(COUNT|KEY_|VALUE_)" | sort\n' > "$HOME/bin/claude"; chmod 755 "$HOME/bin/claude"
sess() { zsh -c "export PATH='$HOME/bin:$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$1' claude"; }
for co in umbrella acme initech globex; do
  s="$(jq -r --arg c "$co" '.companies[$c].settings' "$MAP")"
  chk "$co session gets its own gitconfig" sh -c "test \"\$(zsh -c \"export PATH='$HOME/bin:\$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$s' claude\" | grep VALUE_0)\" = 'GIT_CONFIG_VALUE_0=$G/$co.gitconfig'"
done
chk "hooli session (no gitconfig): no include" test -z "$(sess "$IS" 2>&1)"
chk "calling shell keeps no GIT_CONFIG_*" test -z "$(zsh -c "source '$L'; CLAUDE_COMPANY_SETTINGS='$CS' claude >/dev/null 2>&1; env | grep ^GIT_CONFIG_COUNT")"
chk "umbrella session: scratchpad clone URL rewritten for umbrella org only" sh -c "cd '$HOME/elsewhere' && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0='$G/umbrella.gitconfig' git ls-remote --get-url git@gitlab.com:umbrella-corp/x.git | grep -q '^https://gitlab.com/umbrella-corp/x.git' && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0='$G/umbrella.gitconfig' git ls-remote --get-url git@gitlab.com:globex-group/x.git | grep -q '^git@'"

echo "[ci-guard]"
H="$HOME/.claude/hooks/ci-guard.py"
ci() {  # ci <cwd> <command> [settings] -> allow|ask|deny|none
  local o; o="$(jq -nc --arg c "$1" --arg x "$2" '{tool_name:"Bash",cwd:$c,tool_input:{command:$x}}' \
    | CLAUDE_COMPANY_SETTINGS="${3:-}" python3 "$H" "$MAP")"
  [ -z "$o" ] && echo none || jq -r .hookSpecificOutput.permissionDecision <<<"$o"; }
chk "umbrella app repo (sdk.js): trigger allowed" test "$(ci "$CI/platform/repos/sdk.js" 'glab ci trigger 12' "$CS")" = allow
chk "umbrella worktree in orca of sdk.js: trigger allowed" test "$(ci "$HOME/orca/workspaces/sdk.js/w1" 'glab ci trigger 12' "$CS")" = allow
chk "umbrella infra repo: ask" test "$(ci "$CI/psc/repos/infra" 'glab ci trigger 12' "$CS")" = ask
chk "umbrella unlisted repo (misc): ask" test "$(ci "$CI/psc/repos/misc" 'glab ci trigger 12' "$CS")" = ask
chk "umbrella -R infra remote: ask" test "$(ci "$HOME/elsewhere" 'glab ci trigger 1 -R umbrella-corp/psc/infra' "$CS")" = ask
chk "initech app: allow" test "$(ci "$B/repos/frontend/app" 'glab ci trigger 3' "$BS")" = allow
chk "initech infrastructure/stacks: ask" test "$(ci "$B/repos/infrastructure/stacks" 'glab ci trigger 3' "$BS")" = ask
chk "globex backend still allowed" test "$(ci "$C/repos/backend/core" 'glab ci trigger 3' "$CRS")" = allow
chk "globex gitops still asks" test "$(ci "$C/repos/infrastructure/gitops" 'glab ci trigger 3' "$CRS")" = ask
chk "acme (no ci_jobs): gh workflow run asks" test "$(ci "$K/tools/repos/cli" 'gh workflow run x.yml' "$KS")" = ask
chk "umbrella session in a initech repo: ask" test "$(ci "$B/repos/frontend/app" 'glab ci trigger 3' "$CS")" = ask
chk "piped trigger: ask" test "$(ci "$CI/platform/repos/sdk.js" 'glab ci trigger 1 | cat' "$CS")" = ask

echo "[options and rollback]"
chk "--no-* everything: 0 changes" sh -c "python3 '$S' --no-merge-deny --no-ci-hook --no-git-write --no-git-include | grep -q '^0 change(s)'"
chk "--company limits the scope" sh -c "python3 '$S' --company hooli | grep -q '== session fixes for hooli '"
chk "unknown company stops" sh -c "! python3 '$S' --company nope"
chk "'*' no-prompt policy refused" sh -c "echo '{\"hooli\":{\"no_prompt_repos\":[\"*\"]}}' > '$T/bad.json'; ! python3 '$S' --ci-policy '$T/bad.json'"
o="$(python3 "$S" rollback "$ts" 2>&1)"
chk "rollback dry run lists restores and the new hook" sh -c "grep -q '^< restore' <<'X'
$o
X
grep -q '^- remove .*ci-guard.py' <<'X'
$o
X"
APPLY=1 python3 "$S" rollback "$ts" >/dev/null 2>&1
chk "rollback restores every file and removes the hook" test "$(snap)" = "$orig"
chk "rollback removes backups" test -z "$(find "$HOME" -name '*.bak-sessfix-*')"

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
