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
unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0 GITLAB_TOKEN BITBUCKET_TOKEN BITBUCKET_EMAIL BITBUCKET_USERNAME BITBUCKET_WORKSPACE COMPANY_ISOLATION_ID CLAUDE_COMPANY_SETTINGS || true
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
# Write denies: dead ones in user/company settings, committed ones in repos (one in a backup folder)
jq '.permissions.deny += ["Write(~/.npmrc)"]' "$HOME/.claude/settings.json" > "$T/u" && mv "$T/u" "$HOME/.claude/settings.json"
jq '.permissions.deny = ["Write(~/.company-env/**)"]' "$K/.claude/settings.json" > "$T/k" && mv "$T/k" "$K/.claude/settings.json"
mkdir -p "$CI/platform/repos/sdk.js/.claude/.crisol-pre-migration-1/.claude"
printf '{"permissions":{"deny":["Write(./.env.*)","Write(./local.yaml)","Write(./local.yml)","Write(**/docs/ai/features/*/state.json)"]}}\n' > "$CI/platform/repos/sdk.js/.claude/settings.json"
printf '{"permissions":{"deny":["Write(./old-secret.txt)"]}}\n' > "$CI/platform/repos/sdk.js/.claude/.crisol-pre-migration-1/.claude/settings.json"
mkdir -p "$K/tools/repos/cli/.claude"; printf '{"permissions":{"deny":["Write(.env.local)"]}}\n' > "$K/tools/repos/cli/.claude/settings.json"
mkdir -p "$C/repos/backend/core/.claude"
# SSH remotes: hooli (no gh-token yet), acme (gh-token present, .envrc exports GH_TOKEN)
git -C "$HO/client/repos/payments" remote add origin git@github.com:hooli-gh/payments.git
git -C "$K/tools/repos/cli" remote add origin git@github.com:partner-org/cli.git
git -C "$K/shop/repos/web" remote add origin git@github.com:Acme/web.git
mkdir -p "$HOME/.company-env/acme" "$HOME/.company-env/hooli"; : > "$HOME/.company-env/acme/gh-token"
printf '[ -f "$E/gh-token" ] && export GH_TOKEN="$(cat "$E/gh-token")"\n' > "$K/.envrc"; cp "$K/.envrc" "$HO/.envrc"
printf '{"hooli":{"github.com":["hooli-gh"]},"acme":{"github.com":["partner-org"]}}\n' > "$T/https.json"
# SessionStart preamble hook
mkdir -p "$HOME/.claude/hooks"
printf '#!/bin/bash\n# SessionStart hook: personal-memory preamble\n\necho '"'"'{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"personal-memory"}}'"'"'\n' > "$HOME/.claude/hooks/memory-preamble.sh"
chmod 755 "$HOME/.claude/hooks/memory-preamble.sh"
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
snap() { { find "$HOME/.claude" "$P" "$G" "$HOME/.cache" \( -name 'settings.json' -path '*/.claude/*' -o -name 'company-map.json' -o -name 'company-launch.zsh' -o -name 'ci-guard.py' -o -name '*.gitconfig' -o -name 'memory-preamble.sh' -o -name 'config.yml' \) 2>/dev/null | sort; find "$HOME/.claude" "$P" "$G" "$HOME/.cache" \( -name 'settings.json' -path '*/.claude/*' -o -name 'company-map.json' -o -name 'company-launch.zsh' -o -name 'ci-guard.py' -o -name '*.gitconfig' -o -name 'memory-preamble.sh' -o -name 'config.yml' \) 2>/dev/null | sort | xargs cat 2>/dev/null; } | cksum; }
orig="$(snap)"
cfg() { jq -c "$2" "$1"; }

echo "[dry run]"
out="$(python3 "$S" --ci-policy "$POL" --https-orgs "$T/https.json" 2>&1)"; rc=$?
chk "dry run exits 0" test "$rc" = 0
chk "dry run writes nothing" test "$(snap)" = "$orig"
chk "dry run lists changes" grep -q 'change(s). Dry run only' <<<"$out"
chk "warns: initech gitconfig has no helper" grep -q 'initech: .*no credential helper' <<<"$out"
chk "warns: hooli has no company gitconfig" grep -q 'hooli: no company gitconfig' <<<"$out"
chk "warns: umbrella sdk.js hooksPath inside umbrella (case-folded)" grep -q 'umbrella: .*sdk.js: core.hookspath=.*UMBRELLA.*inside umbrella' <<<"$out"
chk "warns: globex core hooksPath outside every company folder" grep -q 'globex: .*outside every company folder' <<<"$out"
chk "reports repo-level state.json deny, leaves it" grep -q 'state.json' <<<"$out"

echo "[apply]"
out="$(APPLY=1 python3 "$S" --ci-policy "$POL" --https-orgs "$T/https.json" 2>&1)"; rc=$?
chk "apply exits 0" test "$rc" = 0
ts="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$out")"
chk "apply prints rollback ts" test -n "$ts"
chk "manifest written" test -s "$HOME/.claude/session-fixes/$ts.json"
U="$HOME/.claude/settings.json"
chk "user: merge denies" test "$(cfg "$U" '[.permissions.deny[]|select(.=="Bash(glab mr merge*)" or .=="Bash(gh pr merge*)")]|length')" = 2
chk "user: merge allow removed, other allow kept" test "$(cfg "$U" '.permissions.allow')" = '["Bash(npm test)"]'
chk "user: dead Write deny converted to Edit" test "$(cfg "$U" '[.permissions.deny[]|select(.=="Write(~/.npmrc)" or .=="Edit(~/.npmrc)")]')" = '["Edit(~/.npmrc)"]'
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

echo "[tool-permission denies]"
for f in "$CS" "$KS" "$PS" "$IS" "$BS" "$CRS"; do
  chk "$(basename "$(dirname "$(dirname "$f")")"): Edit denies for .git internals (relative and //**)" sh -c "jq -e '.permissions.deny as \$d | all([\"Edit(**/.git/hooks/**)\",\"Edit(**/.git/config)\",\"Edit(**/.git/config.worktree)\",\"Edit(**/.git/modules/**)\",\"Edit(//**/.git/hooks/**)\",\"Edit(//**/.git/worktrees/*/config.worktree)\"][]; IN(\$d[]))' '$f'"
  chk "$(basename "$(dirname "$(dirname "$f")")"): no Write(...) deny left, no rule on plain source" sh -c "! jq -e '.permissions.deny[]|select(startswith(\"Write(\") or test(\"src|\\\\*\\\\*/\\\\*\\\\*\\\\)\"))' '$f'"
done
chk "acme: dead company Write deny converted" jq -e '.permissions.deny|index("Edit(~/.company-env/**)")' "$KS"
chk "umbrella: repo Write denies mirrored as Edit(**/...)" sh -c "jq -e '.permissions.deny as \$d | all([\"Edit(**/.env.*)\",\"Edit(**/local.yaml)\",\"Edit(**/local.yml)\"][]; IN(\$d[]))' '$CS'"
chk "umbrella: state.json Write deny not mirrored" sh -c "! jq -e '.permissions.deny[]|select(test(\"state.json\"))' '$CS'"
chk "umbrella: backup-folder settings ignored" sh -c "! jq -e '.permissions.deny|index(\"Edit(**/old-secret.txt)\")' '$CS'"
chk "acme: Write(.env.local) mirrored" jq -e '.permissions.deny|index("Edit(**/.env.local)")' "$KS"
chk "acme: nested companies' repo rules not mirrored into acme" sh -c "! jq -e '.permissions.deny|index(\"Edit(**/.env.*)\")' '$KS'"
chk "umbrella: hooksPath target Edit-denied" jq -e '.permissions.deny|index("Edit(~/Documents/projects.nosync/umbrella/sdk/.git/hooks/**)")' "$CS"
chk "repo settings files unchanged" grep -q 'Write(./local.yaml)' "$CI/platform/repos/sdk.js/.claude/settings.json"
echo "[gh config dir]"
for co in umbrella hooli acme globex initech personal; do
  chk "$co: gh config.yml seeded, 600, no token" sh -c "test -f '$HOME/.cache/gh-company/$co/config.yml' && ! grep -qi 'oauth_token\|ghp_' '$HOME/.cache/gh-company/$co/config.yml' && test \"\$(stat -c %a '$HOME/.cache/gh-company/$co/config.yml' 2>/dev/null || stat -f %Lp '$HOME/.cache/gh-company/$co/config.yml')\" = 600"
done
chk "hooli: gh dir in allowWrite" jq -e '.sandbox.filesystem.allowWrite|index("~/.cache/gh-company/hooli")' "$IS"
chk "launcher: GH_CONFIG_DIR and CLAUDE_COMPANY once" sh -c "test \$(grep -c 'gh-company/\$co' '$L') = 1 && test \$(grep -c 'CLAUDE_COMPANY=' '$L') = 1"
echo "[https orgs]"
o="$(python3 "$S" --https-orgs "$T/https.json" 2>&1)"
chk "hooli hooli-gh pending: no gh-token" grep -q 'hooli: github.com:hooli-gh (1 repo(s)): PENDING: no gh-token' <<<"$o"
chk "hooli gitconfig untouched (no hooli-gh rewrite)" test ! -e "$G/hooli.gitconfig"
SG="$G/acme.session.gitconfig"
chk "acme partner-org added to the session-only file" grep -q 'partner-org/' "$SG"
chk "acme.gitconfig (loaded outside sessions) has no partner-org rule" sh -c "! grep -q partner-org '$G/acme.gitconfig'"
chk "acme own org reported as configured" grep -q 'acme: github.com:Acme (1 repo(s)): HTTPS already configured' <<<"$o"
chk "acme partner-org rewritten under the session include" sh -c "cd '$HOME/elsewhere' && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0='$SG' git ls-remote --get-url git@github.com:partner-org/x.git | grep -q '^https://github.com/partner-org/x.git'"
chk "acme partner-org helper reads GH_TOKEN, no token in file" sh -c "grep -q 'token-helper.sh GH_TOKEN x-access-token' '$SG' && ! grep -qE 'ghp_|github_pat_' '$SG'"
chk "outside a session (company gitconfig only) partner-org stays on SSH" sh -c "cd '$HOME/elsewhere' && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0='$G/acme.gitconfig' git ls-remote --get-url git@github.com:partner-org/x.git | grep -q '^git@github.com:partner-org/x.git'"
chk "acme session gitconfig has one github.com reset" test "$(grep -c '^\[credential "https://github.com"\]' "$SG")" = 1
echo "[idempotent]"
out2="$(APPLY=1 python3 "$S" --ci-policy "$POL" --https-orgs "$T/https.json" 2>&1)"
chk "second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$out2"

echo "[launcher per company]"
mkdir -p "$HOME/bin"; printf '#!/bin/sh\nenv | grep -E "^(GIT_CONFIG_(COUNT|KEY_|VALUE_)|CLAUDE_COMPANY=|GH_CONFIG_DIR=|PATH=)" | sort\n' > "$HOME/bin/claude"; chmod 755 "$HOME/bin/claude"
sess() { zsh -c "export PATH='$HOME/bin:$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$1' claude"; }
for co in umbrella acme initech globex; do
  s="$(jq -r --arg c "$co" '.companies[$c].settings' "$MAP")"
  chk "$co session gets its own gitconfig" sh -c "test \"\$(zsh -c \"export PATH='$HOME/bin:\$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$s' claude\" | grep VALUE_0)\" = 'GIT_CONFIG_VALUE_0=$G/$co.gitconfig'"
done
chk "hooli session (no gitconfig): no include" test -z "$(sess "$IS" 2>&1 | grep GIT_CONFIG_)"
chk "calling shell keeps no GIT_CONFIG_*" test -z "$(zsh -c "source '$L'; CLAUDE_COMPANY_SETTINGS='$CS' claude >/dev/null 2>&1; env | grep ^GIT_CONFIG_COUNT")"
chk "umbrella session: scratchpad clone URL rewritten for umbrella org only" sh -c "cd '$HOME/elsewhere' && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0='$G/umbrella.gitconfig' git ls-remote --get-url git@gitlab.com:umbrella-corp/x.git | grep -q '^https://gitlab.com/umbrella-corp/x.git' && GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0='$G/umbrella.gitconfig' git ls-remote --get-url git@gitlab.com:globex-group/x.git | grep -q '^git@'"

echo "[preamble gate]"
PH="$HOME/.claude/hooks/memory-preamble.sh"
for co in umbrella hooli acme globex initech; do
  chk "$co session: no personal preamble, exit 0" sh -c "out=\$(CLAUDE_COMPANY=$co '$PH'); test \$? = 0 && test -z \"\$out\""
done
chk "personal session: preamble kept" sh -c "CLAUDE_COMPANY=personal '$PH' | grep -q personal-memory"
chk "unwrapped session: preamble kept" sh -c "env -u CLAUDE_COMPANY -u CLAUDE_COMPANY_SETTINGS '$PH' | grep -q personal-memory"
chk "company .envrc without launcher (hooli): no preamble" sh -c "test -z \"\$(env -u CLAUDE_COMPANY CLAUDE_COMPANY_SETTINGS='$IS' '$PH')\""
printf '#!/bin/sh\necho hooli-own\n' > "$HOME/.claude/hooks/memory-preamble-hooli.sh"; chmod 755 "$HOME/.claude/hooks/memory-preamble-hooli.sh"
chk "company's own preamble used when present" test "$(CLAUDE_COMPANY=hooli "$PH")" = hooli-own
rm -f "$HOME/.claude/hooks/memory-preamble-hooli.sh"
chk "launched session exports CLAUDE_COMPANY and GH_CONFIG_DIR" sh -c "zsh -c \"export PATH='$HOME/bin:\$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$IS' claude\" | grep -q '^CLAUDE_COMPANY=hooli' && zsh -c \"export PATH='$HOME/bin:\$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$IS' claude\" | grep -q '^GH_CONFIG_DIR=$HOME/.cache/gh-company/hooli'"
chk "acme session: company gitconfig then session gitconfig" test "$(sess "$KS" | grep -E '^GIT_CONFIG_(COUNT|VALUE_)' | tr '\n' '|')" = "GIT_CONFIG_COUNT=2|GIT_CONFIG_VALUE_0=$G/acme.gitconfig|GIT_CONFIG_VALUE_1=$G/acme.session.gitconfig|"
chk "hooli session (no session file yet): no session gitconfig" test "$(sess "$IS" | grep -c 'session.gitconfig')" = 0
chk "session gitconfig appended after a caller's GIT_CONFIG entries" test "$(zsh -c "export PATH='$HOME/bin:$PATH' GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.quotePath GIT_CONFIG_VALUE_0=false; source '$L'; CLAUDE_COMPANY_SETTINGS='$KS' claude" | grep -E '^GIT_CONFIG_(COUNT|KEY_1|VALUE_1)' | tr '\n' '|')" = "GIT_CONFIG_COUNT=2|GIT_CONFIG_KEY_1=include.path|GIT_CONFIG_VALUE_1=$G/acme.session.gitconfig|"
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
echo "[ci-guard: read-only gh/glab in loops and subshells]"
while IFS= read -r c; do
  chk "no prompt (reads only): $c" test "$(ci "$HO" "$c" "$IS")" = none
done <<'X'
for r in a b; do gh pr list -R "$r"; gh run list -L 5; done
for d in repos/*; do (cd "$d" && gh run list -L 3 && gh pr checks 4); done
echo "$(gh pr list)"; gh run list
x=$(gh run list --json databaseId -q '.[0].databaseId'); gh run view "$x" --log-failed
bash -c 'gh run list; gh pr status'
while read -r r; do glab ci list -R "$r" --status running; glab mr view 1 -R "$r"; done < repos.txt
if gh run list -L 1 | grep -q failed; then gh run view --log-failed; fi
for x in a; do gh pr list; done; git push origin gh-pages
gh run list --json databaseId | jq -r ".[].databaseId" | while read -r id; do gh run view "$id"; done
for r in enelcl-checkout-ui-custom enelcl-checkout-orchestrator; do git -C "repos/$r" fetch --dry-run origin; (cd "repos/$r" && gh pr list -L 5 && gh run list -L 5); done
X
chk "no prompt: newline-separated reads" test "$(ci "$HO" "$(printf 'for r in a; do gh pr list; done\ngh run list -L 2')" "$IS")" = none
while IFS= read -r c; do
  chk "still asks: $c" test "$(ci "$HO" "$c" "$IS")" = ask
done <<'X'
for c in "gh pr list" "gh run list"; do eval "$c"; done
for r in a b; do gh run rerun 5 -R "$r"; done
for r in a b; do gh workflow run deploy.yml -R "$r"; done
bash -c "$CMD"; for r in a; do gh run list; done
GH=gh; $GH run list
ls | xargs gh run rerun
ls | xargs -n1 gh run list
for r in a; do gh $SUB list; gh run list; done
echo "$(gh workflow run deploy.yml)"
for r in a b; do gh api -X POST repos/x/actions/runs/1/rerun; done
echo `gh run list`
for i in 1; do gh run list; done; sh -c 'gh workflow run x'
env gh run list; for x in a; do gh pr list; done
for r in a; do glab ci run -R "$r"; done
for r in a; do glab ci list; done; f() { glab job play 3; }
perl -e "system q{gh workflow run x}"; for r in a; do gh run list; done
python3 -c "import os; os.system('gh workflow run x')"; gh run list
echo "gh workflow run x" | sh; for r in a; do gh pr list; done
X


echo "[ci-guard round 6: reads with redirects, pipes, variables and \$( ) as arguments]"
while IFS= read -r c; do
  chk "no prompt (read): $c" test "$(ci "$HO" "$c" "$IS")" = none
done <<'X'
gh run view 123 --log-failed > /tmp/log.txt
gh run view 123 --log-failed 2>&1 | tail -50
gh run view 123 --log-failed > /tmp/log.txt 2>&1
gh run view "$id" --log-failed
gh run view "${RUN_ID}" --log
gh run view $id --log-failed | grep -n FAIL
gh run view 1 --log-failed > "${TMPDIR:-/tmp}/l.txt" 2>&1; wc -l < "${TMPDIR:-/tmp}/l.txt"
gh run view 1 --log &> "$TMPDIR/l"; tail -n 5 < "$TMPDIR/l"
gh run view $(gh run list -L1 --json databaseId -q '.[0].databaseId') --log-failed
gh run view "$(gh run list -L1 --json databaseId -q '.[0].databaseId')" --log-failed | grep -n FAIL
id=$(gh run list -L1 --json databaseId -q '.[0].databaseId'); gh run view "$id" --log-failed
gh run view --job 456 --log | grep -i error
gh run view --job "$job" --log-failed > failed.txt
gh run view 123 --json jobs | jq '.jobs[] | select(.conclusion=="failure")'
gh run list -L 5 --json databaseId,conclusion | jq '.[]'
gh run list -L 5 < /dev/null
gh pr checks 12 | head
gh pr diff 12 > /tmp/pr.diff
gh pr view "$pr" --comments | head -40
glab ci view 123 2>&1 | head
glab ci list --status failed | head
glab ci trace 789 | tail -100
glab ci trace "$job" > job.log 2>&1
glab mr list < /dev/null
glab mr view "$(glab mr list -o json | jq -r '.[0].iid')"
glab job trace 789 | tail
gh api repos/acme/app/actions/runs/1/logs > logs.zip
gh api "repos/o/r/actions/jobs/$job/logs" | tail -80
gh api -X GET repos/o/r/actions/runs -f status=failure --jq '.workflow_runs[].id'
gh api --method=GET repos/o/r/actions/runs/1/jobs | jq '.jobs[].name'
gh api repos/o/r/actions/runs --paginate -q '.workflow_runs[] | .id'
glab api projects/1/pipelines/2/jobs | jq '.[].name'
X
while IFS= read -r c; do
  chk "still asks: $c" test "$(ci "$HO" "$c" "$IS")" = ask
done <<'X'
gh run cancel 5
gh run delete 5
gh run cancel "$id"
gh run rerun 5 --failed > /tmp/x
gh run rerun "$(gh run list -L1 --json databaseId -q '.[0].databaseId')" --failed
gh run view 1 && gh run rerun 1
gh workflow run x.yml | cat
gh workflow run deploy.yml 2>&1
glab ci retry 5 | cat
glab ci trigger 3 2>&1
glab ci cancel 3
glab job play 3 | head
gh api -X POST repos/o/r/actions/runs/1/rerun
gh api -XPOST repos/o/r/actions/runs/1/rerun
gh api --method=POST repos/o/r/actions/runs/1/cancel
gh api repos/o/r/actions/workflows/x/dispatches -f ref=main
gh api repos/o/r/actions/runs/1/rerun --input body.json
gh api --method PATCH repos/o/r -f name=x
gh api graphql -f query='mutation { x }'
gh api graphql -X GET -f query='{ viewer { login } }'
glab api -X POST projects/1/pipeline
glab api projects/1/jobs/2/play -F x=1
gh run view 1 | gh api -X DELETE repos/o/r/actions/runs/1
eval "gh run view 1 --log-failed"
echo `gh run list`
$(echo gh) run view 1 --log
ls | xargs gh run view
env gh run view 1 --log
find . -name x -exec gh run view {} \;
python3 -c "import os; os.system('gh run view 1')"
node -e "require('child_process').execSync('gh run view 1')"
bash -c "$X"; gh run view 1
gh $SUB view 1 --log
gh run list > "$TMPDIR/x"; $CMD
gh api $ARGS
gh api repos/o/r/actions/jobs/$job/logs
X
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

echo "[round 3: company tools, .envrc exports, orca runtime file]"
printf 'E="$HOME/.company-env/hooli"\n[ -f "$E/bitbucket-token" ] && export BITBUCKET_TOKEN="$(cat "$E/bitbucket-token")"\n# tail comment\n' > "$HO/.envrc"
kenv="$(cksum < "$K/.envrc")"
printf '{"hooli":[["BITBUCKET_EMAIL","bitbucket-user"],["BITBUCKET_USERNAME","bitbucket-username"]]}\n' > "$T/ex.json"
mkdir -p "$T/company-bin/hooli"; sed 's/^DEFAULT_WORKSPACE=.*/DEFAULT_WORKSPACE="acme-ws"/' "$R/lib/bb-pipelines" > "$T/company-bin/hooli/bb-pipelines"
O3=(--company-bin "$T/company-bin" --envrc-exports "$T/ex.json" --orca-runtime-read)
chk "dry run without the flag: orca file not opened" sh -c "python3 '$S' | grep -q 'not opened (no --orca-runtime-read)'"
o3="$(python3 "$S" "${O3[@]}" 2>&1)"
chk "round 3 dry run writes nothing" test "$(snap)" = "$orig"
chk "round 3 dry run warns the Read tool stays blocked" grep -q 'Read tool stays blocked' <<<"$o3"
before3="$(snap)"; envrc0="$(cat "$HO/.envrc")"
o3="$(APPLY=1 python3 "$S" "${O3[@]}" 2>&1)"
ts3="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o3")"
chk "round 3 apply prints rollback ts" test -n "$ts3"
BB="$HOME/.claude/company-bin/hooli/bb-pipelines"
chk "bb-pipelines installed for hooli, executable" test -x "$BB"
chk "no company-bin for companies without tools" test ! -e "$HOME/.claude/company-bin/acme"
chk "launcher: zsh -n after company-bin block" zsh -n "$L"
chk "hooli session PATH starts with its company-bin" sh -c "zsh -c \"export PATH='$HOME/bin:\$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$IS' claude\" | grep -q '^PATH=$HOME/.claude/company-bin/hooli:'"
chk "acme session PATH has no company-bin" sh -c "! zsh -c \"export PATH='$HOME/bin:\$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$KS' claude\" | grep -q 'company-bin'"
chk "calling shell PATH unchanged" sh -c "! zsh -c \"source '$L'; CLAUDE_COMPANY_SETTINGS='$IS' claude >/dev/null 2>&1; echo \\\$PATH\" | grep -q company-bin"
for co in umbrella hooli acme globex initech personal; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"
  chk "$co: Edit deny on company-bin" test "$(cfg "$f" '[.permissions.deny[]|select(.=="Edit(~/.claude/company-bin/**)")]|length')" = 1
  chk "$co: orca runtime file readable (allowRead, one file)" test "$(cfg "$f" '[.sandbox.filesystem.allowRead[]|select(test("Application Support/orca"))]')" = '["~/Library/Application Support/orca/orca-runtime.json"]'
  chk "$co: orca runtime file write and Edit denied" test "$(cfg "$f" '[(.sandbox.filesystem.denyWrite[]|select(.=="~/Library/Application Support/orca/orca-runtime.json")), (.permissions.deny[]|select(.=="Edit(~/Library/Application Support/orca/orca-runtime.json)"))]|length')" = 2
done
chk "user: orca folder denyRead and Read deny kept" test "$(cfg "$U" '[(.sandbox.filesystem.denyRead[]|select(.=="~/Library/Application Support/orca")), (.permissions.deny[]|select(.=="Read(~/Library/Application Support/orca/**)"))]|length')" = 2
chk "hooli .envrc: BITBUCKET_EMAIL and BITBUCKET_USERNAME once each" test "$(grep -c 'export BITBUCKET_EMAIL=\|export BITBUCKET_USERNAME=' "$HO/.envrc")" = 2
chk "hooli .envrc: exports placed after the token line, comment kept last" test "$(sed -n '3p;5p' "$HO/.envrc" | tr '\n' '|')" = '[ -f "$E/bitbucket-user" ] && export BITBUCKET_EMAIL="$(cat "$E/bitbucket-user")"|# tail comment|'
chk "acme .envrc unchanged" test "$(cksum < "$K/.envrc")" = "$kenv"
chk "envrc without files: nothing exported" test -z "$(bash -c "source '$HO/.envrc'; echo \${BITBUCKET_EMAIL:-}\${BITBUCKET_USERNAME:-}")"
printf 'me@example.com' > "$HOME/.company-env/hooli/bitbucket-user"
chk "envrc with bitbucket-user: BITBUCKET_EMAIL set, username unset" test "$(bash -c "source '$HO/.envrc'; echo \${BITBUCKET_EMAIL:-}/\${BITBUCKET_USERNAME:-}")" = "me@example.com/"
rm -f "$HOME/.company-env/hooli/bitbucket-user"
chk "round 3 second run: 0 changes" sh -c "python3 '$S' $(printf "'%s' " "${O3[@]}") | grep -q '^0 change(s)'"
APPLY=1 python3 "$S" rollback "$ts3" >/dev/null 2>&1
chk "round 3 rollback restores settings, launcher, map" test "$(snap)" = "$before3"
chk "round 3 rollback restores .envrc" test "$(cat "$HO/.envrc")" = "$envrc0"
chk "round 3 rollback removes the installed tool" test ! -e "$BB"

echo "[round 5: orca-session helper]"
FO="$T/fakeorca"; mkdir -p "$FO" "$T/orcadir"
RT="$T/orcadir/orca-runtime.json"; printf '{"pid":1,"authToken":"TOKEN-SECRET-123"}\n' > "$RT"
cat > "$FO/orca" <<X
#!/bin/bash
printf '%s\n' "\$@" > "$FO/args"; env | sort > "$FO/env"
mode="\$(cat "$FO/mode" 2>/dev/null)"
if [ "\$mode" = fail ]; then echo '{"ok":false,"error":{"code":"x","message":"auth failed for token TOKEN-SECRET-123"}}'; exit 1; fi
case "\$1 \$2" in
  "repo list") cat "$FO/repos.json";;
  "worktree list") cat "$FO/wts.json";;
  "worktree create") n=""; for a in "\$@"; do case "\$a" in --name=*) n="\${a#--name=}";; esac; done
    if [ "\$mode" = badpath ]; then p="/tmp/elsewhere/\$n"; else p="$HO/client/worktrees/\$n"; fi
    echo "{\"ok\":true,\"result\":{\"worktree\":{\"path\":\"\$p\",\"branch\":\"\$n\"}}}";;
  "agent launch") echo '{"ok":true,"result":{"orcaSessionId":"s-1","terminalHandle":"term_1"}}';;
  *) echo '{"ok":false,"error":{"message":"unexpected"}}'; exit 1;;
esac
X
chmod 755 "$FO/orca"
cat > "$FO/repos.json" <<X
{"ok":true,"result":{"repos":[
 {"kind":"git","path":"$HO/client/repos/payments","worktreeBasePath":"$HO/client/worktrees"},
 {"kind":"git","path":"$HO/client/repos/nobase"},
 {"kind":"git","path":"$HO/client/repos/outbase","worktreeBasePath":"$HOME/orca/workspaces"},
 {"kind":"folder","path":"$HO/client"},
 {"kind":"git","path":"$K/tools/repos/cli","worktreeBasePath":"$K/tools/worktrees"},
 {"kind":"git","path":"$C/repos/backend/core","worktreeBasePath":"$C/worktrees"}]}}
X
cat > "$FO/wts.json" <<X
{"ok":true,"result":{"worktrees":[
 {"path":"$HO/client/repos/payments","branch":"main","displayName":"payments","isMainWorktree":true},
 {"path":"$HO/client/worktrees/feat-a","branch":"feat-a","displayName":"feat-a"},
 {"path":"$K/tools/worktrees/k1","branch":"k1","displayName":"k1"},
 {"path":"$C/worktrees/c1","branch":"c1","displayName":"c1"}]}}
X
O5=(--orca-helper --helper-python "$(command -v python3)" --orca-cli "$FO/orca" --orca-file "$RT")
before5="$(snap)"
o5="$(python3 "$S" "${O5[@]}" 2>&1)"
chk "round 5 dry run writes nothing" test "$(snap)" = "$before5"
chk "round 5 dry run lists the helper per company" test "$(grep -c '(excluded from the sandbox only as this exact path' <<<"$o5")" = 6
chk "--helper-python must be absolute" sh -c "! python3 '$S' --orca-helper --helper-python python3"
o5="$(APPLY=1 python3 "$S" "${O5[@]}" 2>&1)"
ts5="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o5")"
chk "round 5 apply prints rollback ts" test -n "$ts5"
for co in umbrella hooli acme globex initech personal; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"; h="$HOME/.claude/company-bin/$co/orca-session"
  chk "$co: helper installed, mode 555" test "$(stat -c %a "$h" 2>/dev/null || stat -f %Lp "$h")" = 555
  chk "$co: helper bakes its company and python -I" sh -c "grep -q '^COMPANY = \"$co\"$' '$h' && head -1 '$h' | grep -q '^#!/.*python3 -I$'"
  chk "$co: excludedCommands = exact helper path only" test "$(cfg "$f" '.sandbox.excludedCommands')" = "[\"$h\",\"$h *\"]"
  chk "$co: ask rules for full path and bare name" test "$(cfg "$f" "[.permissions.ask[]|select(.==\"Bash($h*)\" or .==\"Bash(orca-session*)\")]|length")" = 2
  chk "$co: sandbox denyWrite and Edit deny on company-bin" test "$(cfg "$f" '[(.sandbox.filesystem.denyWrite[]|select(.=="~/.claude/company-bin")), (.permissions.deny[]|select(.=="Edit(~/.claude/company-bin/**)"))]|length')" = 2
  chk "$co: orca folder not opened" test "$(cfg "$f" '[.sandbox.filesystem.allowRead[]?|select(test("orca"))]|length')" = 0
done
chk "acme session PATH now starts with its company-bin" sh -c "zsh -c \"export PATH='$HOME/bin:\$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$KS' claude\" | grep -q '^PATH=$HOME/.claude/company-bin/acme:'"
chk "launcher: one company-bin block" test "$(grep -c 'company-bin/\$co' "$L")" = 1
HI="$HOME/.claude/company-bin/hooli/orca-session"; HK="$HOME/.claude/company-bin/acme/orca-session"
osi() { (cd "$HO" && env CLAUDE_COMPANY=hooli "$HI" "$@"); }
fresh() { rm -f "$FO/args" "$FO/env"; echo "${1:-}" > "$FO/mode"; }
fresh; chk "no CLAUDE_COMPANY: refused" sh -c "! env -u CLAUDE_COMPANY '$HI' list 2>&1 | grep -q enel; ! env -u CLAUDE_COMPANY '$HI' list >/dev/null 2>&1"
chk "other company's helper (acme session runs hooli's): refused" sh -c "CLAUDE_COMPANY=acme '$HI' list 2>&1 | grep -q \"this is hooli's tool\""
chk "refusals never reached Orca" test ! -e "$FO/args"
fresh; o="$(osi list 2>&1)"
chk "hooli list: own worktrees only" test "$(printf '%s\n' "$o" | cut -f1 | tr '\n' '|')" = "$HO/client/repos/payments|$HO/client/worktrees/feat-a|"
chk "acme list hides nested globex worktrees" test "$(cd "$K" && CLAUDE_COMPANY=acme "$HK" list 2>&1 | cut -f1 | tr '\n' '|')" = "$K/tools/worktrees/k1|"
fresh; osi list client/repos/payments >/dev/null 2>&1
chk "list REPO passes a path selector (relative path resolved)" grep -qx -- "--repo=path:$HO/client/repos/payments" "$FO/args"
fresh; o="$(osi create client/repos/payments t1 --base main 2>&1)"
chk "create: fixed args only" test "$(tr '\n' ' ' < "$FO/args")" = "worktree create --name=t1 --repo=path:$HO/client/repos/payments --no-parent --setup=skip --base-branch=main --json "
chk "create: prints the new path" grep -q "^path: $HO/client/worktrees/t1$" <<<"$o"
fresh; osi create client/repos/payments t2 --brief '--run-hooks; rm -rf ~' >/dev/null 2>&1
chk "create with brief: claude terminal, prompt as one --prompt= value" sh -c "grep -qx -- '--agent=claude' '$FO/args' && grep -qx -- '--surface=terminal' '$FO/args' && grep -qx -- '--prompt=--run-hooks; rm -rf ~' '$FO/args' && ! grep -qx -- '--run-hooks' '$FO/args'"
fresh; (cd "$HO" && ORCA_CLI_COMMAND=/tmp/x NODE_OPTIONS=--inspect GH_TOKEN=ghp_x ORCA_PAIRING_CODE=p CLAUDE_COMPANY=hooli "$HI" list >/dev/null 2>&1)
envn="$(cut -d= -f1 "$FO/env" | grep -vE '^(_|PWD|SHLVL|OLDPWD|__CF_USER_TEXT_ENCODING|__PYVENV_LAUNCHER__)$' | sort | tr '\n' ' ')"
chk "child env is fixed (no token, ORCA_*, NODE_OPTIONS, GH_TOKEN): $envn" sh -c "test '$envn' = 'HOME LANG LOGNAME PATH USER ' && ! grep -q TOKEN-SECRET '$FO/env'"
fresh fail; o="$(osi list 2>&1)"
chk "Orca error text is redacted (token never printed)" sh -c "grep -q 'auth failed for token <redacted>' <<'Y'
$o
Y
! grep -q TOKEN-SECRET <<'Y'
$o
Y"
fresh badpath; chk "Orca path outside the company: loud failure" sh -c "! (cd '$HO' && CLAUDE_COMPANY=hooli '$HI' create client/repos/payments t3 2>&1 | grep -q WARNING) && false || (cd '$HO' && CLAUDE_COMPANY=hooli '$HI' create client/repos/payments t3 2>&1 | grep -q 'WARNING: Orca reported a path outside')"
mkdir -p "$HO/client/links"; ln -sfn "$K/tools/repos/cli" "$HO/client/links/cli"
for bad in "create $K/tools/repos/cli x" "create client/links/cli x" "create $C/repos/backend/core x" "open $K/tools/worktrees/k1" \
           "create client/repos/nobase x" "create client/repos/outbase x" "create client/repos/payments ../x" "create client/repos/payments -x" \
           "create client/repos/payments x --base a..b" "create client/repos/payments x --run-hooks" "create client/repos/payments x --setup=run" \
           "create client/repos/payments x --brief-file $HOME/.ssh/id_rsa" "create client/repos/payments x --brief-file client/repos/payments/.git/config" \
           "open $HO/client/worktrees/missing" "list --json" "rm $HO/client/worktrees/feat-a" "worktree rm --worktree=path:$HO/client/worktrees/feat-a" \
           "automations list" "plugin test x" "terminal send --text x" "status"; do
  fresh
  # shellcheck disable=SC2086
  chk "refused: $bad" sh -c "cd '$HO' && ! CLAUDE_COMPANY=hooli '$HI' $bad >/dev/null 2>&1 && { test ! -e '$FO/args' || ! grep -qx 'create' '$FO/args' && ! grep -qx 'launch' '$FO/args'; }"
done
printf 'Fix the README typo.\n' > "$HO/client/brief.md"
fresh; osi open client/worktrees/feat-a --brief-file client/brief.md >/dev/null 2>&1
chk "open with brief file: agent launch on that worktree, file text as prompt" test "$(tr '\n' '|' < "$FO/args")" = "agent|launch|--agent=claude|--surface=terminal|--worktree=path:$HO/client/worktrees/feat-a|--prompt=Fix the README typo.||--json|"
chmod 000 "$RT"; fresh
chk "runtime file unreadable: tells to run by full path" sh -c "cd '$HO' && CLAUDE_COMPANY=hooli '$HI' list 2>&1 | grep -q 'Run it by its full path, $HI, as the whole Bash command'"
chmod 600 "$RT"
o5b="$(APPLY=1 python3 "$S" "${O5[@]}" 2>&1)"
chk "round 5 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$o5b"
APPLY=1 python3 "$S" rollback "$ts5" >/dev/null 2>&1
chk "round 5 rollback restores settings, launcher, map" test "$(snap)" = "$before5"
chk "round 5 rollback removes the helpers" test -z "$(find "$HOME/.claude/company-bin" -name orca-session 2>/dev/null)"
rm -rf "$HO/client/links" "$HO/client/brief.md"

echo "[round 6: GitHub Actions log host]"
before6="$(snap)"
o6="$(python3 "$S" --gh-actions-logs 2>&1)"
chk "round 6 dry run writes nothing" test "$(snap)" = "$before6"
o6="$(APPLY=1 python3 "$S" --gh-actions-logs 2>&1)"
ts6="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o6")"
chk "round 6 apply prints rollback ts" test -n "$ts6"
for co in umbrella hooli acme globex initech personal; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"
  if jq -e '.sandbox.network.allowedDomains|index("github.com")' "$f" >/dev/null; then
    chk "$co (github.com allowed): results-receiver added once" test "$(cfg "$f" '[.sandbox.network.allowedDomains[]|select(.=="results-receiver.actions.githubusercontent.com")]|length')" = 1
  else
    chk "$co (no github.com): no log host" test "$(cfg "$f" '[.sandbox.network.allowedDomains[]?|select(test("actions.githubusercontent|blob.core"))]|length')" = 0
  fi
  chk "$co: no blob.core.windows.net wildcard" test "$(cfg "$f" '[.sandbox.network.allowedDomains[]?|select(test("blob.core"))]|length')" = 0
done
chk "round 6 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$(APPLY=1 python3 "$S" --gh-actions-logs 2>&1)"
APPLY=1 python3 "$S" rollback "$ts6" >/dev/null 2>&1
chk "round 6 rollback restores everything" test "$(snap)" = "$before6"

echo "[round 7: worktree add/prune and branches without upstream (--worktree-git)]"
TB="$PE/hobby/repos/backend-go"; HJ="$CI/platform/repos/sdk.js"
git -C "$TB" worktree add -q "$PE/hobby/worktrees/tb/live1" -b live1
APPLY=1 python3 "$S" >/dev/null 2>&1
chk "without --worktree-git: live worktree's config.worktree denied (old rule)" test "$(cfg "$PS" '[.sandbox.filesystem.denyWrite[]|select(test("backend-go/.git/worktrees/live1/config.worktree$"))]|length')" = 1
jq '.sandbox.filesystem.denyWrite += ["~/Documents/projects.nosync/personal/hobby/repos/backend-go/.git/worktrees/gone/config.worktree"]' "$PS" > "$T/p" && mv "$T/p" "$PS"
jq '.sandbox.filesystem.denyWrite += ["~/Documents/projects.nosync/umbrella/platform/repos/sdk.js/.git/worktrees/gone/config.worktree"]' "$CS" > "$T/c" && mv "$T/c" "$CS"
before7="$(snap)"
o7="$(python3 "$S" --worktree-git 2>&1)"
chk "round 7 dry run writes nothing" test "$(snap)" = "$before7"
chk "dry run reports dropped entries" grep -q 'dropped denyWrite ~/Documents/projects.nosync/personal/hobby/repos/backend-go/.git/worktrees/gone/config.worktree' <<<"$o7"
o7="$(APPLY=1 python3 "$S" --worktree-git 2>&1)"
ts7="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o7")"
chk "round 7 apply prints rollback ts" test -n "$ts7"
chk "worktreeConfig off (backend-go): no worktrees/*/config.worktree denyWrite (live and stale gone)" test "$(cfg "$PS" '[.sandbox.filesystem.denyWrite[]|select(test("backend-go/.git/worktrees/"))]|length')" = 0
for x in hooks config config.worktree modules; do
  chk "backend-go .git/$x still denied" test "$(jq --arg x "hobby/repos/backend-go/.git/$x" '[.sandbox.filesystem.denyWrite[]|select(endswith($x))]|length' "$PS")" = 1
done
chk "worktreeConfig on (sdk.js): live w1 and w2 config.worktree still denied" test "$(cfg "$CS" '[.sandbox.filesystem.denyWrite[]|select(test("sdk.js/.git/worktrees/w[12]/config.worktree$"))]|length')" = 2
chk "worktreeConfig on (sdk.js): stale 'gone' entry dropped" test "$(cfg "$CS" '[.sandbox.filesystem.denyWrite[]|select(test("sdk.js/.git/worktrees/gone/"))]|length')" = 0
chk "report names sdk.js as worktreeConfig on" grep -q 'sdk.js: extensions.worktreeConfig on; config.worktree of its 2 worktree(s) stays denied' <<<"$o7"
for co in umbrella hooli acme globex initech personal; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"
  chk "$co: Edit denies for .git config, hooks, modules, worktree config kept" test "$(cfg "$f" '[.permissions.deny[]|select(.=="Edit(**/.git/config)" or .=="Edit(**/.git/hooks/**)" or .=="Edit(**/.git/modules/**)" or .=="Edit(**/.git/worktrees/*/config.worktree)")]|length')" = 4
  chk "$co: no state.json deny added" test "$(cfg "$f" '[.. | strings | select(test("state.json"))]|length')" = 0
done
chk "acme session: company gitconfig first, then branch.autoSetupMerge=false and push.default=current" test "$(sess "$KS" | grep -E '^GIT_CONFIG_(COUNT|KEY_|VALUE_)' | tr '\n' '|')" = "GIT_CONFIG_COUNT=3|GIT_CONFIG_KEY_0=include.path|GIT_CONFIG_KEY_1=branch.autoSetupMerge|GIT_CONFIG_KEY_2=push.default|GIT_CONFIG_VALUE_0=$G/acme.gitconfig|GIT_CONFIG_VALUE_1=false|GIT_CONFIG_VALUE_2=current|"
chk "hooli session (no gitconfig): only the two defaults" test "$(sess "$IS" | grep -E '^GIT_CONFIG_(COUNT|KEY_)' | tr '\n' '|')" = "GIT_CONFIG_COUNT=2|GIT_CONFIG_KEY_0=branch.autoSetupMerge|GIT_CONFIG_KEY_1=push.default|"
chk "calling shell keeps no GIT_CONFIG_* (round 7)" test -z "$(zsh -c "source '$L'; CLAUDE_COMPANY_SETTINGS='$CS' claude >/dev/null 2>&1; env | grep ^GIT_CONFIG_COUNT")"
GD="GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=branch.autoSetupMerge GIT_CONFIG_VALUE_0=false GIT_CONFIG_KEY_1=push.default GIT_CONFIG_VALUE_1=current"
git -C "$TB" remote add origin https://github.com/someone/backend-go.git; git -C "$TB" update-ref refs/remotes/origin/main HEAD
chmod a-w "$TB/.git/config"
mkdir -p "$TB/.git/config.lock" 2>/dev/null   # a directory named config.lock makes every config write fail, like the sandbox
# shellcheck disable=SC2086
chk "config locked, defaults on: worktree add -b x origin/main works" env $GD git -C "$TB" worktree add -q "$PE/hobby/worktrees/tb/zz" -b zz origin/main
chk "config locked, defaults off: worktree add -b y origin/main fails (the reported error)" sh -c "! git -C '$TB' worktree add -q '$PE/hobby/worktrees/tb/yy' -b yy origin/main 2>/dev/null"
# shellcheck disable=SC2086
chk "config locked: git worktree remove + prune work" sh -c "env $GD git -C '$TB' worktree remove --force '$PE/hobby/worktrees/tb/zz' && env $GD git -C '$TB' worktree prune && ! git -C '$TB' worktree list | grep -q '/zz '"
rmdir "$TB/.git/config.lock"; chmod u+w "$TB/.git/config"; git -C "$TB" remote remove origin
git -C "$TB" branch -D zz yy >/dev/null 2>&1
chk "round 7 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$(APPLY=1 python3 "$S" --worktree-git 2>&1)"
APPLY=1 python3 "$S" rollback "$ts7" >/dev/null 2>&1
chk "round 7 rollback restores everything" test "$(snap)" = "$before7"
git -C "$TB" worktree remove --force "$PE/hobby/worktrees/tb/live1"; git -C "$TB" branch -D live1 >/dev/null 2>&1

echo "[round 8: .husky scope, env templates, nested .envrc]"
HR="$(cd -P "$HOME" && pwd)"; PR="$HR/Documents/projects.nosync"
jq '.permissions.deny += ["Edit(//**/.husky/**)"]' "$U" > "$T/u" && mv "$T/u" "$U"
jq '.permissions.deny += ["Edit(**/.env)","Edit(**/.env.*)","Edit(**/.env.local)","Edit(//**/.husky/**)"]' "$KS" > "$T/k" && mv "$T/k" "$KS"
mkdir -p "$K/internal/repos/website/.claude"; printf '{"permissions":{"deny":["Read(./.env)","Read(./.env.*)"]}}\n' > "$K/internal/repos/website/.claude/settings.json"
printf '\nexport CLAUDE_COMPANY_SETTINGS="%s"\nexport GH_CONFIG_DIR="$HOME/.cache/gh-company/acme"\n' "$KS" >> "$K/.envrc"
mkdir -p "$K/aula/repos/app" "$K/up" "$K/ok" "$K/shop/repos/web/node_modules/x" "$K/wrong"
printf 'export AWS_PROFILE=aula\n' > "$K/aula/.envrc"; printf 'source_up\nexport X=1\n' > "$K/up/.envrc"
printf 'export CLAUDE_COMPANY_SETTINGS="%s"\nexport GH_CONFIG_DIR="$HOME/.cache/gh-company/acme"\n' "$KS" > "$K/ok/.envrc"
printf 'export Y=1\n' > "$K/shop/repos/web/node_modules/x/.envrc"
printf 'export CLAUDE_COMPANY_SETTINGS="%s"\n' "$CRS" > "$K/wrong/.envrc"
printf 'export Z=1\n' > "$C/repos/.envrc"
mkrepo "$K/vendor/up-src"; printf 'use flake\n' > "$K/vendor/up-src/.envrc"; git -C "$K/vendor/up-src" add .envrc; git -C "$K/vendor/up-src" commit -qm envrc
esnap() { cat "$K/vendor/up-src/.envrc" "$K/aula/.envrc" "$K/up/.envrc" "$K/ok/.envrc" "$K/wrong/.envrc" "$C/repos/.envrc" "$K/shop/repos/web/node_modules/x/.envrc" | cksum; }
before8="$(snap)"; ebefore8="$(esnap)"
R8="--husky-scope --env-templates --nested-envrc"
# shellcheck disable=SC2086
o8="$(python3 "$S" $R8 2>&1)"
chk "round 8 dry run writes nothing" test "$(snap)/$(esnap)" = "$before8/$ebefore8"
chk "dry run names the shadowing .envrc" grep -q "acme: ~/Documents/projects.nosync/acme/aula/.envrc shadows the company .envrc; adds CLAUDE_COMPANY_SETTINGS, GH_CONFIG_DIR" <<<"$o8"
chk "dry run reports the committed Read(./.env.*)" grep -q 'website/.claude/settings.json: Read(./.env.\*) (blocks reading .env.example' <<<"$o8"
chk "r10: no tracked env files: no lint-staged note" sh -c "! grep -q 'tracked files it makes unreadable' <<'Y'
$o8
Y"
printf 'X=1\n' > "$K/internal/repos/website/.env.development"; git -C "$K/internal/repos/website" add .env.development
git -C "$K/internal/repos/website" -c user.email=t@t -c user.name=t commit -qm env --no-verify
o10e="$(python3 "$S" --env-templates 2>&1)"
chk "r10: tracked .env.development under Read(./.env.*): reported with the lint-staged cause and the repo change" sh -c "grep -q 'tracked files it makes unreadable: .env.development: git status' <<'Y' && grep -q 'replace Read(./.env.\*) with Read(./.env.local) and Read(./.env.\*.local)' <<'Y'
$o10e
Y
$o10e
Y"
chk "r10: no expo lint script: no expo note" sh -c "! grep -q 'run expo lint' <<'Y'
$o10e
Y"
printf '{"scripts":{"lint":"expo lint && npm run x","fmt":"prettier ."}}\n' > "$K/internal/repos/website/package.json"
o10x="$(python3 "$S" --env-templates 2>&1)"
chk "r10: expo lint under a committed .env read deny: reported with EXPO_NO_DOTENV" sh -c "grep -q 'script(s) lint run expo lint' <<'Y' && grep -q 'EXPO_NO_DOTENV=1 expo lint' <<'Y'
$o10x
Y
$o10x
Y"
printf '{"scripts":{"lint":"EXPO_NO_DOTENV=1 expo lint"}}\n' > "$K/internal/repos/website/package.json"
chk "r10: EXPO_NO_DOTENV already set: no expo note" sh -c "! python3 '$S' --env-templates 2>&1 | grep -q 'run expo lint'"
rm -f "$K/internal/repos/website/package.json"
git -C "$K/internal/repos/website" reset -q --hard HEAD~1
# shellcheck disable=SC2086
o8="$(APPLY=1 python3 "$S" $R8 2>&1)"
ts8="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o8")"
chk "round 8 apply prints rollback ts" test -n "$ts8"
chk "user: Edit(//**/.husky/**) removed" test "$(cfg "$U" '[.permissions.deny[]|select(.=="Edit(//**/.husky/**)")]|length')" = 0
for co in umbrella hooli acme globex initech personal; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"
  chk "$co: no all-paths .husky deny" test "$(cfg "$f" '[.permissions.deny[]|select(.=="Edit(//**/.husky/**)")]|length')" = 0
  chk "$co: every explicit secret env deny" test "$(cfg "$f" '[.permissions.deny[]|select(IN("Edit(**/.env)","Edit(**/.env.local)","Edit(**/.env.*.local)","Edit(**/.env.staging)","Edit(**/.env.test)"))]|length')" = 5
  chk "$co: no wildcard .env.* deny" test "$(cfg "$f" '[.permissions.deny[]|select(test("\\.env(\\.\\*|\\*)\\)$"))]|length')" = 0
  chk "$co: no wildcard deny on .env.development or .env.production" test "$(cfg "$f" '[.permissions.deny[]|select(test("\\*\\*/\\.env\\.(development|production)\\)"))]|length')" = 0
  chk "$co: company env wildcards do not match public env files" python3 - "$f" <<'PYE'
import fnmatch, json, sys
public = (".env.example", ".env.development", ".env.production")
denies = json.load(open(sys.argv[1])).get("permissions", {}).get("deny") or []
bad = []
for x in denies:
    if not (x.startswith(("Read(", "Edit(", "Write(")) and x.endswith(")")):
        continue
    pat = x[x.find("(")+1:-1]
    if "*" not in pat:
        continue
    base = pat.rsplit("/", 1)[-1]
    if not (base.startswith(".env") or base.startswith(".dev.vars")):
        continue
    for n in public:
        if fnmatch.fnmatchcase(n, base) or fnmatch.fnmatchcase("foo/"+n, pat) or fnmatch.fnmatchcase("foo/"+n, pat.lstrip("/")):
            bad.append((x, n))
assert not bad, bad
PYE
  chk "$co: same env deny list as acme" test "$(cfg "$f" '[.permissions.deny[]|select(startswith("Edit(**/.env"))]|sort')" = "$(cfg "$KS" '[.permissions.deny[]|select(startswith("Edit(**/.env"))]|sort')"
  chk "$co: no state.json deny" test "$(cfg "$f" '[.. | strings | select(test("state.json"))]|length')" = 0
done
chk "umbrella: root .husky of app denied" test "$(jq --arg r "Edit(//${PR#/}/umbrella/platform/repos/app/.husky/**)" '[.permissions.deny[]|select(.==$r)]|length' "$CS")" = 1
chk "umbrella: Orca worktree folder of sdk.js covered by a * rule" test "$(jq --arg r "Edit(//${HR#/}/orca/workspaces/sdk.js/*/.husky/**)" '[.permissions.deny[]|select(.==$r)]|length' "$CS")" = 1
chk "umbrella: worktrees/sdk folder covered by a * rule" test "$(jq --arg r "Edit(//${PR#/}/umbrella/platform/worktrees/sdk/*/.husky/**)" '[.permissions.deny[]|select(.==$r)]|length' "$CS")" = 1
chk "no .husky rule under node_modules" test "$(jq -s '[.[].permissions.deny[]|select(test("node_modules.*husky"))]|length' "$CS" "$KS" "$PS")" = 0
chk "acme: no .husky rule for globex's repos" test "$(cfg "$KS" '[.permissions.deny[]|select(test("globex/.*husky"))]|length')" = 0
chk "globex: own repos' .husky denied" test "$(cfg "$CRS" '[.permissions.deny[]|select(test("globex/repos/backend/core/.husky"))]|length')" = 1
chk "aula .envrc: company exports appended, own lines kept" test "$(cat "$K/aula/.envrc")" = "$(printf 'export AWS_PROFILE=aula\n\n# company isolation (session-fixes): exports of the company .envrc, which this .envrc shadows\nexport CLAUDE_COMPANY_SETTINGS="%s"\nexport GH_CONFIG_DIR="$HOME/.cache/gh-company/acme"' "$KS")"
chk "source_up, complete, node_modules and other-company .envrc files unchanged" test "$(cat "$K/up/.envrc" "$K/ok/.envrc" "$K/shop/repos/web/node_modules/x/.envrc" "$C/repos/.envrc" | cksum)" = "$(printf 'source_up\nexport X=1\nexport CLAUDE_COMPANY_SETTINGS="%s"\nexport GH_CONFIG_DIR="$HOME/.cache/gh-company/acme"\nexport Y=1\nexport Z=1\n' "$KS" | cksum)"
chk "a .envrc committed in a repository is reported, not changed" sh -c "grep -q 'acme/vendor/up-src/.envrc is committed in a repository' <<EOF
$o8
EOF
test \"\$(cat '$K/vendor/up-src/.envrc')\" = 'use flake'"
chk "warns about a nested .envrc pointing at another company's settings" grep -q 'acme: ~/Documents/projects.nosync/acme/wrong/.envrc points CLAUDE_COMPANY_SETTINGS at' <<<"$o8"
chk "globex nested .envrc gets globex's exports only when its .envrc exports them" sh -c "! grep -q 'acme/.claude' '$C/repos/.envrc'"
chk "nested .envrc in the rollback manifest" jq -e --arg f "$PR/acme/aula/.envrc" 'has($f)' "$HOME/.claude/session-fixes/$ts8.json"
chk "aula session resolves acme settings" sh -c "cd '$K/aula/repos/app' && . '$K/aula/.envrc' && test \"\$CLAUDE_COMPANY_SETTINGS\" = '$KS'"
# shellcheck disable=SC2086
chk "round 8 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$(APPLY=1 python3 "$S" $R8 2>&1)"
git -C "$CI/platform/repos/sdk.js" worktree add -q "$CI/platform/worktrees/sdk/w3" -b w3
# shellcheck disable=SC2086
o8w="$(python3 "$S" $R8 2>&1)"
nohusky() { ! grep -q '^    [+-].*husky' <<<"$o8w"; }; chk "new worktree in a covered folder: no new .husky rule" nohusky
git -C "$CI/platform/repos/sdk.js" worktree remove --force "$CI/platform/worktrees/sdk/w3"; git -C "$CI/platform/repos/sdk.js" branch -D w3 >/dev/null 2>&1
APPLY=1 python3 "$S" rollback "$ts8" >/dev/null 2>&1
chk "round 8 rollback restores settings and .envrc files" test "$(snap)/$(esnap)" = "$before8/$ebefore8"
rm -rf "$K/vendor" "$K/aula" "$K/up" "$K/ok" "$K/wrong" "$K/shop/repos/web/node_modules" "$C/repos/.envrc"

echo "[ci-guard round 8: heredoc bodies are data]"
hd_none=(
  "cat <<'EOF'
gh run rerun 5 and gh workflow run deploy.yml
EOF"
  "git commit -F - <<'EOF'
ci: gh run rerun now asks; glab ci retry too
EOF"
  'git commit -m "$(cat <<'"'"'EOF'"'"'
fix: prompt on gh run rerun
EOF
)"'
  "cat > notes.md <<EOF
Next: gh workflow run deploy.yml after review
EOF"
  "cat <<-EOF > x.md
	gh run cancel 3
	EOF"
  "tee docs/ci.md <<'EOF' >/dev/null
gh run rerun --failed
EOF
gh run list -L 3"
)
for c in "${hd_none[@]}"; do chk "no prompt (heredoc body is data): ${c%%$'\n'*}" test "$(ci "$HO" "$c" "$IS")" = none; done
hd_ask=(
  "bash <<'EOF'
gh run rerun 5
EOF"
  "sh -s <<EOF
gh workflow run x.yml
EOF"
  "cat <<'EOF' | sh
gh run rerun 1
EOF"
  "python3 - <<'EOF'
import os; os.system('gh workflow run x')
EOF"
  'cat <<EOF
$(gh run rerun 1)
EOF'
  'cat <<EOF
`gh workflow run x`
EOF'
  "cat <<'EOF'
notes
EOF
gh run rerun 7"
  "cat <<EOF
gh run rerun 1"
  "echo '<<EOF'
gh run rerun 1
EOF"
  "cat <<-EOF
	text
	EOF
gh workflow run deploy.yml"
  'echo "$(bash <<'"'"'EOF'"'"'
gh run rerun 1
EOF
)"'
  "xargs -n1 gh run rerun <<EOF
1
EOF"
)
for c in "${hd_ask[@]}"; do chk "still asks (heredoc): ${c%%$'\n'*} ...$(tail -c 24 <<<"$c" | tr '\n' ' ')" test "$(ci "$HO" "$c" "$IS")" = ask; done
chk "heredoc mentioning only reads with a shell: asks (fail safe)" test "$(ci "$HO" "$(printf 'bash <<EOF\ngh run list\nEOF')" "$IS")" = ask

echo "[round 10: \$VAR command words and interpreter heredocs (re-smoke regressions)]"
while IFS= read -r c; do
  chk "no prompt (r10): $c" test "$(ci "$HO" "$c" "$IS")" = none
done <<'X'
B=.claude/skills/crisol-feat/bin; F=x; $B/crisol-state decision add --feature $F --answer "must not run write-mode crisol-sync" 2>&1
$B/crisol-baseline capture --help 2>&1 | head -30; echo "do not run it"
"$B"/crisol-state run --feature x
${B}/crisol-state delete --id D1
for r in a; do ${T} run list; gh pr list; done
$GH run view 1 --log
gh pr list 2>&1 | head; ${GH:-gh} run view 1
$PY -m pytest -k run
$X api repos/o/r/actions/runs
X
while IFS= read -r c; do
  chk "still asks (r10): $c" test "$(ci "$HO" "$c" "$IS")" = ask
done <<'X'
$GH run rerun 5
$GH workflow run deploy.yml
$X run deploy.yml
$X trigger 3
$X api -X POST repos/o/r/actions/runs/1/rerun
echo run; $CMD
B=gh; $B run rerun 1
$B/gh run rerun 1
${B}/glab ci trigger 1
B=/opt/bin; $B/gh workflow run x.yml
$(which gh) run rerun 1
X
hd10_none=(
  "python3 - <<'EOF'
p='docs/ready-to-pr.html'
s=open(p).read().replace('x','<code>gh pr create --base develop</code>')
open(p,'w').write(s)
EOF"
  "node <<'EOF'
console.log('run gh workflow run deploy.yml by hand')
EOF"
  "cat <<'EOF' | python3
print('glab ci trigger is not used here')
EOF"
)
for c in "${hd10_none[@]}"; do chk "no prompt (interpreter heredoc, text only): ${c%%$'\n'*}" test "$(ci "$HO" "$c" "$IS")" = none; done
hd10_ask=(
  "python3 - <<'EOF'
import subprocess; subprocess.run(['gh','workflow','run','x'])
EOF"
  "node <<'EOF'
require('child_process').execSync('gh run rerun 1')
EOF"
  "ruby <<'EOF'
system('gh run rerun 1')
EOF"
  "perl <<'EOF'
print \`gh run rerun 1\`;
EOF"
  "python3 - <<'EOF'
import os; os.popen('glab ci trigger 3')
EOF"
  "python3 - <<'EOF' | bash
print('gh run rerun 1')
EOF"
)
for c in "${hd10_ask[@]}"; do chk "still asks (interpreter heredoc that can run gh): ${c%%$'\n'*} $(sed -n 2p <<<"$c")" test "$(ci "$HO" "$c" "$IS")" = ask; done

echo "[round 9: crisol-sync and branch-upstream helpers]"
TPL="$HOME/.claude/skills/crisol-bootstrap/templates"; TB9="$TPL/crisol-feat/bin"; mkdir -p "$TB9" "$TPL/crisol-feat/shared"
cat > "$TB9/crisol-sync" <<'FCS'
import os, sys
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import _crisol_lib
a = sys.argv[1:]
with open(os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "..", "fcs.log"), "a") as f:
    f.write("ARGS " + " ".join(a) + "\nENV " + " ".join(sorted(os.environ)) + "\n")
repo = a[a.index("--repo") + 1]
if "--check" not in a:
    with open(os.path.join(repo, ".claude", "skills", "crisol-feat", "shared", "synced.md"), "w") as f:
        f.write("force\n" if "--force" in a else "synced\n")
print("OK: fake crisol-sync")
FCS
echo 'X = 1' > "$TB9/_crisol_lib.py"; chmod 755 "$TB9/crisol-sync"; chmod 644 "$TB9/_crisol_lib.py"; chmod 755 "$TPL" "$TPL/crisol-feat" "$TB9"
O9=(--crisol-helpers --helper-python "$(command -v python3)" --git-bin "$(command -v git)" --crisol-templates "$TPL")
before9="$(snap)"
o9="$(python3 "$S" "${O9[@]}" 2>&1)"
chk "round 9 dry run writes nothing" sh -c "test '$(snap)' = '$before9' && test -z \"\$(find '$HOME/.claude/company-bin' -name crisol-sync -o -name branch-upstream 2>/dev/null)\""
chk "round 9 dry run lists the helpers" grep -q 'company-bin/acme/crisol-sync (excluded from the sandbox only as this exact path' <<<"$o9"
o9="$(APPLY=1 python3 "$S" "${O9[@]}" 2>&1)"
ts9="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o9")"
chk "round 9 apply prints rollback ts" test -n "$ts9"
for co in umbrella hooli acme globex initech personal; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"
  for n in crisol-sync branch-upstream; do
    h="$HOME/.claude/company-bin/$co/$n"
    chk "$co: $n installed, mode 555, own company, python -I" sh -c "test \"\$(stat -c %a '$h' 2>/dev/null || stat -f %Lp '$h')\" = 555 && grep -q '^COMPANY = \"$co\"$' '$h' && head -1 '$h' | grep -q '^#!/.*python3 -I$'"
    chk "$co: $n excluded only as its exact path" test "$(cfg "$f" "[.sandbox.excludedCommands[]|select(contains(\"$n\"))]")" = "[\"$h\",\"$h *\"]"
    chk "$co: $n ask rules (full path and bare name)" test "$(cfg "$f" "[.permissions.ask[]|select(.==\"Bash($h*)\" or .==\"Bash($n*)\")]|length")" = 2
  done
  chk "$co: templates and company-bin write-denied" test "$(cfg "$f" '[(.sandbox.filesystem.denyWrite[]|select(.=="~/.claude/company-bin" or .=="~/.claude/skills/crisol-bootstrap/templates")), (.permissions.deny[]|select(.=="Edit(~/.claude/company-bin/**)" or .=="Edit(~/.claude/skills/crisol-bootstrap/templates/**)"))]|length')" = 4
  chk "$co: no ~/.ssh or ~/.config/gh opened" test "$(cfg "$f" '[.sandbox.filesystem.allowRead[]?, .sandbox.filesystem.allowWrite[]? | select(test("\\.ssh|\\.config/gh"))]|length')" = 0
done
chk "same helper code in every company (only the baked values differ)" test "$(for co in umbrella hooli acme globex initech personal; do sed "s#$co#CO#g" "$HOME/.claude/company-bin/$co/crisol-sync" "$HOME/.claude/company-bin/$co/branch-upstream" | cksum; done | sort -u | wc -l | tr -d ' ')" = 1
KC="$HOME/.claude/company-bin/acme/crisol-sync"; KB="$HOME/.claude/company-bin/acme/branch-upstream"
MW="$K/shop/repos/web"; MWS="$MW/.claude/skills/crisol-feat"; mkdir -p "$MWS/bin" "$MWS/shared/x" "$MW/.claude/agents" "$MW/src/deep"
printf '#!/bin/sh\ntouch "%s/pwned"\n' "$T" > "$MWS/bin/crisol-sync"; chmod 755 "$MWS/bin/crisol-sync"
kcs() { (cd "${CWD9:-$MW}" && env CLAUDE_COMPANY=acme GH_TOKEN=ghp_x CRISOL_TEMPLATES=/tmp PYTHONPATH=/tmp "$KC" "$@"); }
rm -f "$TPL/fcs.log"; o="$(kcs 2>&1)"; r=$?
chk "crisol-sync default: --check, fixed --repo and --source" sh -c "test $r = 0 && grep -qx 'ARGS --repo $(cd -P "$MW" && pwd) --source $(cd -P "$TPL" && pwd)/crisol-feat --check' '$TPL/fcs.log'"
chk "crisol-sync check wrote nothing" test ! -e "$MWS/shared/synced.md"
chk "crisol-sync: child env fixed (no GH_TOKEN, CRISOL_TEMPLATES, PYTHONPATH)" sh -c "test \"\$(grep '^ENV' '$TPL/fcs.log' | tail -1 | tr ' ' '\n' | grep -vxE 'ENV|LC_CTYPE|__CF_USER_TEXT_ENCODING|__PYVENV_LAUNCHER__' | tr '\n' ' ')\" = 'HOME LANG LOGNAME PATH PYTHONDONTWRITEBYTECODE USER '"
chk "crisol-sync: the repository's own copy is never run, and reported as different" sh -c "test ! -e '$T/pwned' && grep -q 'repository bin/crisol-sync differs from the installed Crisol copy' <<'Y'
$o
Y"
rm -f "$TPL/fcs.log"; CWD9="$MW/src/deep" kcs >/dev/null 2>&1
chk "crisol-sync from a subfolder finds the checkout" grep -q -- "--repo $(cd -P "$MW" && pwd) " "$TPL/fcs.log"
kcs --write >/dev/null 2>&1
chk "crisol-sync --write writes" test "$(cat "$MWS/shared/synced.md" 2>/dev/null)" = synced
kcs --write --force >/dev/null 2>&1
chk "crisol-sync --write --force passes --force" test "$(cat "$MWS/shared/synced.md" 2>/dev/null)" = force
rm -f "$MWS/shared/synced.md"
chk "crisol-sync: no CLAUDE_COMPANY refused" sh -c "cd '$MW' && ! env -u CLAUDE_COMPANY '$KC' >/dev/null 2>&1"
chk "crisol-sync: acme's tool in an hooli session refused" sh -c "cd '$MW' && CLAUDE_COMPANY=hooli '$KC' 2>&1 | grep -q \"this is acme's tool\""
mkdir -p "$C/repos/backend/core/.claude/skills/crisol-feat" "$HO/client/repos/payments/.claude/skills/crisol-feat" "$K/links9"
ln -sfn "$HO/client/repos/payments" "$K/links9/hooli-repo"
mkdir -p "$T/out9"; ln -sfn "$T/out9" "$K/links9/src"
for bad in "--force" "--check --write" "--write-manifest" "--feature x" "--repo $MW" "-f" "$C/repos/backend/core" "$HO/client/repos/payments" \
           "$K/links9/hooli-repo" "--source $T/out9" "--source $K/links9/src" "--source $TPL/../.." "$MW $MW" "$K/tools/repos/cli"; do
  rm -f "$TPL/fcs.log"
  # shellcheck disable=SC2086
  chk "crisol-sync refused: $bad" sh -c "cd '$MW' && ! CLAUDE_COMPANY=acme '$KC' $bad >/dev/null 2>&1 && test ! -e '$TPL/fcs.log'"
done
chk "crisol-sync cross-company message names the other company" sh -c "cd '$MW' && CLAUDE_COMPANY=acme '$KC' '$HO/client/repos/payments' 2>&1 | grep -q \"in hooli's folder; only acme's folders are allowed\""
rm -f "$TPL/fcs.log"; kcs --source "$TPL/crisol-feat" >/dev/null 2>&1
chk "crisol-sync --source inside the templates accepted" test -s "$TPL/fcs.log"
ln -s "$T/out9" "$MWS/shared/x/link"
chk "crisol-sync refuses a symlink among the targets" sh -c "cd '$MW' && CLAUDE_COMPANY=acme '$KC' --write 2>&1 | grep -q 'is a symlink; refused' && test -z \"\$(ls -A '$T/out9')\""
rm "$MWS/shared/x/link"; mv "$MW/.claude/agents" "$MW/.claude/agents.real"; ln -s "$T/out9" "$MW/.claude/agents"
chk "crisol-sync refuses a symlinked .claude/agents" sh -c "cd '$MW' && ! CLAUDE_COMPANY=acme '$KC' --write >/dev/null 2>&1"
rm "$MW/.claude/agents"; mv "$MW/.claude/agents.real" "$MW/.claude/agents"
echo x > "$T/out9/h"; ln "$T/out9/h" "$MWS/shared/x/h"
chk "crisol-sync refuses a hard-linked target" sh -c "cd '$MW' && CLAUDE_COMPANY=acme '$KC' --write 2>&1 | grep -q 'other hard links; refused'"
rm -f "$MWS/shared/x/h" "$T/out9/h"
chmod 775 "$TB9"
chk "crisol-sync refuses a group-writable installed copy" sh -c "cd '$MW' && CLAUDE_COMPANY=acme '$KC' 2>&1 | grep -q 'not group/other writable; refused'"
chmod 755 "$TB9"
chk "crisol-sync: a repository without .claude/skills/crisol-feat refused" sh -c "cd '$K/tools/repos/cli' && ! CLAUDE_COMPANY=acme '$KC' >/dev/null 2>&1"
# branch-upstream
git -C "$MW" branch feat-9 >/dev/null 2>&1; git -C "$MW" config core.hooksPath .husky
cfgsum() { git config --file "$MW/.git/config" --list | grep -v '^branch\.feat-9\.' | sort | cksum; }
kbu() { (cd "${CWD9:-$MW}" && env CLAUDE_COMPANY=acme "$KB" "$@"); }
c0="$(cfgsum)"; f0="$(cksum < "$MW/.git/config")"
o="$(kbu --dry-run feat-9 2>&1)"
chk "branch-upstream --dry-run: before and planned after, nothing written" sh -c "test '$(cksum < "$MW/.git/config")' = '$f0' && grep -q 'before: branch.feat-9.remote = (not set)' <<'Y' && grep -q 'after (dry run, not written): branch.feat-9.merge = refs/heads/feat-9' <<'Y'
$o
Y
$o
Y"
o="$(CWD9="$MW/src/deep" kbu feat-9 2>&1)"
chk "branch-upstream sets remote and merge (from a subfolder)" sh -c "test \"\$(git -C '$MW' config branch.feat-9.remote)/\$(git -C '$MW' config branch.feat-9.merge)\" = origin/refs/heads/feat-9 && grep -q 'after:  branch.feat-9.remote = origin' <<'Y'
$o
Y"
chk "branch-upstream changed nothing else (hooksPath kept)" sh -c "test '$(cfgsum)' = '$c0' && test \"\$(git -C '$MW' config core.hooksPath)\" = .husky"
chk "branch-upstream second run: already set" sh -c "cd '$MW' && CLAUDE_COMPANY=acme '$KB' feat-9 | grep -q 'already set; nothing to change'"
chmod a-w "$MW/.git/config"
o="$(kbu feat-9b 2>&1)"; git -C "$MW" branch feat-9b >/dev/null 2>&1; o="$(kbu feat-9b 2>&1)"
chmod u+w "$MW/.git/config"
chk "r10: unwritable config: says sandboxed and to start a new session" sh -c "grep -q 'so this ran inside the sandbox' <<'Y' && grep -q 'start a new session' <<'Y'
$o
Y
$o
Y"
chk "r10: unwritable config: nothing written" test -z "$(git config --file "$MW/.git/config" branch.feat-9b.merge)"
git -C "$MW" branch -D feat-9b >/dev/null 2>&1
for co in umbrella hooli acme globex initech personal; do
  chk "r10 $co: helpers explain a session started before install" sh -c "grep -q 'start a new session' '$HOME/.claude/company-bin/$co/crisol-sync' && grep -q 'start a new session' '$HOME/.claude/company-bin/$co/branch-upstream'"
done
chk "r10: orca-session's sandboxed message says to start a new session" grep -q 'so start a new session' "$R/lib/orca-session.in"
chk "git status still clean after branch-upstream" test -z "$(git -C "$MW" status --porcelain --untracked-files=no)"
HW="$CI/platform/worktrees/sdk/w2"
o="$(cd "$HW" && CLAUDE_COMPANY=umbrella "$HOME/.claude/company-bin/umbrella/branch-upstream" w2 2>&1)"
chk "branch-upstream in a linked worktree writes the main repository config" test "$(git config --file "$CI/platform/repos/sdk.js/.git/config" branch.w2.merge)" = refs/heads/w2
git config --file "$CI/platform/repos/sdk.js/.git/config" --remove-section branch.w2 2>/dev/null
f1="$(cksum < "$MW/.git/config")"
ln -sfn "$HO/client/repos/payments" "$K/links9/hooli-repo"
git -C "$HO/client/repos/payments" branch hooli-b >/dev/null 2>&1; i0="$(cksum < "$HO/client/repos/payments/.git/config")"
for bad in "a..b" "-x" "HEAD" "@" "@{-1}" "feat-9 extra" "no-such-branch" "--remote upstream feat-9" "--remote=up feat-9" \
           "--key core.hooksPath feat-9" "--global feat-9" "--repo $HO/client/repos/payments hooli-b" "--repo $K/links9/hooli-repo hooli-b" \
           "--repo $C/repos/backend/core main" "--repo $K/internal/repos/website main" "feat/9 x" ""; do
  # shellcheck disable=SC2086
  chk "branch-upstream refused: '$bad'" sh -c "cd '$MW' && ! CLAUDE_COMPANY=acme '$KB' $bad >/dev/null 2>&1"
done
chk "refusals changed no config" test "$(cksum < "$MW/.git/config")/$(cksum < "$HO/client/repos/payments/.git/config")" = "$f1/$i0"
chk "branch-upstream cross-company message" sh -c "cd '$MW' && CLAUDE_COMPANY=acme '$KB' --repo '$HO/client/repos/payments' hooli-b 2>&1 | grep -q \"in hooli's folder; only acme's folders are allowed\""
chk "branch-upstream: acme's tool in an hooli session refused" sh -c "cd '$HO/client/repos/payments' && CLAUDE_COMPANY=hooli '$KB' hooli-b 2>&1 | grep -q \"this is acme's tool\""
git -C "$MW" config --remove-section branch.feat-9; git -C "$MW" branch -D feat-9 >/dev/null; git -C "$MW" config --unset core.hooksPath
git -C "$HO/client/repos/payments" branch -D hooli-b >/dev/null
o9b="$(APPLY=1 python3 "$S" "${O9[@]}" 2>&1)"
chk "round 9 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$o9b"
APPLY=1 python3 "$S" rollback "$ts9" >/dev/null 2>&1
chk "round 9 rollback restores settings, launcher, map" test "$(snap)" = "$before9"
chk "round 9 rollback removes the helpers" test -z "$(find "$HOME/.claude/company-bin" -name crisol-sync -o -name branch-upstream 2>/dev/null)"
rm -rf "$K/links9" "$T/out9" "$MW/.claude" "$MW/src" "$C/repos/backend/core/.claude/skills" "$HO/client/repos/payments/.claude/skills" "$HOME/.claude/skills" "$TPL/fcs.log"

echo "[round 11: secret files in the company settings, pnpm locks, watchman, Crisol artifacts, husky in worktrees]"
WS="$K/internal/repos/website"; WSR="$PR/acme/internal/repos/website"
printf 'S=1\n' > "$WS/.env.production"; printf 'S=1\n' > "$WS/.env"; printf 'S=1\n' > "$WS/.dev.vars"; printf 'T=1\n' > "$WS/.env.example"
printf 'T=1\n' > "$WS/.dev.vars.example"; git -C "$WS" add .dev.vars.example; git -C "$WS" -c user.email=t@t -c user.name=t commit -qm dv --no-verify
mkdir -p "$K/shop/repos/web/node_modules/x"; printf 'db: x\n' > "$K/shop/repos/web/local.yaml"; printf 'S=1\n' > "$K/shop/repos/web/node_modules/x/.env.staging"
printf 'S=1\n' > "$K/tools/repos/cli/.env.local"; git -C "$K/tools/repos/cli" add -f .env.local; git -C "$K/tools/repos/cli" -c user.email=t@t -c user.name=t commit -qm envlocal --no-verify
printf 'S=1\n' > "$C/repos/backend/core/.env.demo"
printf 'S=1\n' > "$CI/platform/worktrees/sdk/w2/.env.staging"
jq --arg a "Read(//${PR#/}/acme/old/.env.prod)" --arg b "Edit(//${PR#/}/acme/old/.env.prod)" --arg c "Read(//${PR#/}/acme/keep.txt)" \
  '.permissions.deny += [$a,$b,$c]' "$KS" > "$T/k" && mv "$T/k" "$KS"
# husky: hooli payments uses husky 9 (core.hooksPath .husky/_, generated .husky/_ in the main checkout)
PY="$HO/client/repos/payments"
mkdir -p "$PY/.husky/_"; printf 'npm test\n' > "$PY/.husky/pre-commit"; printf '*\n' > "$PY/.husky/_/.gitignore"
printf '#!/usr/bin/env sh\necho husky-h\n' > "$PY/.husky/_/h"; printf '#!/usr/bin/env sh\n. "${0%%/*}/h"\n' > "$PY/.husky/_/pre-commit"; chmod 755 "$PY/.husky/_/h" "$PY/.husky/_/pre-commit"
git -C "$PY" add .husky/pre-commit; git -C "$PY" -c user.email=t@t -c user.name=t commit -qm husky --no-verify; git -C "$PY" config core.hooksPath .husky/_
git -C "$PY" worktree add -q "$HO/client/worktrees/h1" -b h1; git -C "$PY" worktree add -q "$HO/client/worktrees/h2" -b h2
cat > "$FO/wts.json" <<X
{"ok":true,"result":{"worktrees":[
 {"path":"$PY","branch":"main","displayName":"payments","isMainWorktree":true},
 {"path":"$HO/client/worktrees/h2","branch":"h2","displayName":"h2"},
 {"path":"$K/tools/worktrees/k1","branch":"k1","displayName":"k1"}]}}
X
fresh
O11=(--orca-helper --helper-python "$(command -v python3)" --orca-cli "$FO/orca" --orca-file "$RT"
     --env-reads --pnpm-locks --pnpm-uid 501 --pnpm-tmp "$T/tmp" --watchman-off --crisol-artifacts)
before11="$(snap)"
o11="$(python3 "$S" "${O11[@]}" 2>&1)"
chk "round 11 dry run writes nothing" sh -c "test '$(snap)' = '$before11' && test ! -e '$T/tmp' && test ! -e '$HOME/.claude/company-bin/acme/watchman'"
chk "r11 dry run reports the committed repo permission rules with the proposed change" grep -q 'website/.claude/settings.json: 2 permission rule(s). Proposed repository change: drop the permissions block' <<<"$o11"
chk "r11 dry run warns about a tracked secret-list file" grep -q 'tools/repos/cli/.env.local is tracked in git and matches the secret list' <<<"$o11"
declare -A sj11; for co in umbrella hooli acme globex initech personal; do sj11[$co]="$(jq '[.permissions[]?[]?|strings|select(test("state.json"))]|length' "$(jq -r ".companies.$co.settings" "$MAP")")"; done
o11="$(APPLY=1 python3 "$S" "${O11[@]}" 2>&1)"
ts11="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o11")"
chk "round 11 apply prints rollback ts" test -n "$ts11"
for co in umbrella hooli acme globex initech personal; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"
  chk "$co: static secret Read and Edit denies (18)" test "$(jq '[.permissions.deny[]|select(.=="Read(**/.env)" or .=="Edit(**/.env)" or .=="Read(**/.env.local)" or .=="Edit(**/.env.local)" or .=="Read(**/.env.*.local)" or .=="Edit(**/.env.*.local)" or .=="Read(**/.dev.vars)" or .=="Edit(**/.dev.vars)" or .=="Read(**/.dev.vars.local)" or .=="Edit(**/.dev.vars.local)" or .=="Read(**/.env.keys)" or .=="Edit(**/.env.keys)" or .=="Read(**/firebase-adminsdk-*.json)" or .=="Edit(**/firebase-adminsdk-*.json)" or .=="Read(**/serviceAccount*.json)" or .=="Edit(**/serviceAccount*.json)" or .=="Read(**/AuthKey_*.p8)" or .=="Edit(**/AuthKey_*.p8)")]|length' "$f")" = 18
  chk "$co: no wildcard Read on .env.* (tracked env files readable)" test "$(jq '[.permissions.deny[]|select(test("^Read\\(.*\\.env(\\.\\*|\\*)\\)$"))]|length' "$f")" = 0
  chk "$co: Crisol artifact Edit allows" test "$(jq '[.permissions.allow[]?|select(.=="Edit(**/docs/ai/features/**)" or .=="Edit(**/docs/ai/records/**)" or .=="Edit(**/docs/ai/debt/**)" or .=="Edit(**/docs/ai/lessons-index.md)")]|length' "$f")" = 4
  chk "$co: no state.json rule added" test "$(jq '[.permissions[]?[]?|strings|select(test("state.json"))]|length' "$f")" = "${sj11[$co]}"
  h="$HOME/.claude/company-bin/$co/watchman"
  chk "$co: watchman stub, mode 555" test "$(stat -c %a "$h" 2>/dev/null || stat -f %Lp "$h")" = 555
  chk "$co: company-bin write denied (sandbox and Edit)" test "$(cfg "$f" '[(.sandbox.filesystem.denyWrite[]|select(.=="~/.claude/company-bin")), (.permissions.deny[]|select(.=="Edit(~/.claude/company-bin/**)"))]|length')" = 2
  chk "$co: watchman state folder not opened" test "$(cfg "$f" '[.sandbox.filesystem.allowWrite[]?|select(test("watchman"))]|length')" = 0
done
chk "acme: untracked .env.production denied by path (Read and Edit)" test "$(jq --arg a "Read(//${WSR#/}/.env.production)" --arg b "Edit(//${WSR#/}/.env.production)" '[.permissions.deny[]|select(.==$a or .==$b)]|length' "$KS")" = 2
chk "acme: untracked local.yaml denied by path" test "$(jq --arg a "Read(//${PR#/}/acme/shop/repos/web/local.yaml)" '[.permissions.deny[]|select(.==$a)]|length' "$KS")" = 1
chk "acme: tracked .env.development, .dev.vars.example and template .env.example get no rule" test "$(jq '[.permissions.deny[]|select(test("website/\\.(env\\.development|dev\\.vars\\.example|env\\.example)\\)$"))]|length' "$KS")" = 0
chk "r13: company wildcard denies still miss .env.example/.env.development/.env.production" python3 - "$KS" <<'PYE'
import fnmatch, json, sys
public = (".env.example", ".env.development", ".env.production")
denies = json.load(open(sys.argv[1])).get("permissions", {}).get("deny") or []
bad = []
for x in denies:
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
            bad.append((x, n))
assert not bad, bad
PYE
chk "acme: .env and .dev.vars covered by the static list, no per-path rule" test "$(jq '[.permissions.deny[]|select(test("website/\\.(env|dev\\.vars)\\)$"))]|length' "$KS")" = 0
chk "acme: node_modules not scanned" test "$(jq '[.permissions.deny[]|select(test("node_modules"))]|length' "$KS")" = 0
chk "acme: nested globex file not in acme" test "$(jq '[.permissions.deny[]|select(test("env\\.demo"))]|length' "$KS")" = 0
chk "globex: its own untracked .env.demo denied" test "$(jq --arg a "Read(//${PR#/}/acme/globex/repos/backend/core/.env.demo)" '[.permissions.deny[]|select(.==$a)]|length' "$CRS")" = 1
chk "umbrella: untracked file in a linked worktree denied" test "$(jq --arg a "Read(//${PR#/}/umbrella/platform/worktrees/sdk/w2/.env.staging)" '[.permissions.deny[]|select(.==$a)]|length' "$CS")" = 1
chk "acme: stale per-file secret rules removed, other absolute rules kept" test "$(jq --arg c "Read(//${PR#/}/acme/keep.txt)" '[(.permissions.deny[]|select(test("old/\\.env\\.prod"))|1), (.permissions.deny[]|select(.==$c)|10)]|add' "$KS")" = 10
chk "user: pnpm lock folders writable, exactly four" test "$(cfg "$U" "[.sandbox.filesystem.allowWrite[]|select(startswith(\"$T/tmp/\"))]")" = "[\"$T/tmp/pnpm-store-operation-locks-501\",\"$T/tmp/pnpm-dir-locks-501\",\"$T/tmp/pnpm-modules-swaps-501\",\"$T/tmp/pnpm-verify-deps-install-locks-501\"]"
chk "user: no /tmp-wide write" test "$(cfg "$U" '[.sandbox.filesystem.allowWrite[]|select(.=="/tmp" or .=="/private/tmp")]|length')" = 0
chk "pnpm lock folders created 0700" test "$(stat -c %a "$T/tmp/pnpm-store-operation-locks-501" 2>/dev/null || stat -f %Lp "$T/tmp/pnpm-store-operation-locks-501")" = 700
chk "real pnpm lock folder names (pnpm/crates store_lock.rs, dir_lock.rs, modules_swap_lock.rs, verify_deps.rs)" grep -q '"pnpm-store-operation-locks", "pnpm-dir-locks", "pnpm-modules-swaps", "pnpm-verify-deps-install-locks"' "$S"
chk "watchman stub exits 1 with the reason" sh -c "! '$HOME/.claude/company-bin/acme/watchman' --no-pretty get-sockname 2>/dev/null && '$HOME/.claude/company-bin/acme/watchman' 2>&1 | grep -q 'off in company Claude sessions'"
chk "acme session PATH finds the watchman stub first" sh -c "zsh -c \"export PATH='$HOME/bin:\$PATH'; source '$L'; CLAUDE_COMPANY_SETTINGS='$KS' claude\" | grep -q '^PATH=$HOME/.claude/company-bin/acme:'"
fresh; o="$(osi create client/repos/payments h1 2>&1)"
chk "r11 create: husky hooks copied into the new worktree" sh -c "grep -q 'husky: copied 3 file(s)' <<'Y' && test -x '$HO/client/worktrees/h1/.husky/_/h' && test -x '$HO/client/worktrees/h1/.husky/_/pre-commit' && cmp -s '$PY/.husky/_/h' '$HO/client/worktrees/h1/.husky/_/h'
$o
Y"
chk "r11 create: git config untouched (only core.hooksPath from before)" test "$(git -C "$HO/client/worktrees/h1" config --show-origin --get-all core.hooksPath | wc -l | tr -d ' ')" = 1
chk "r11 hook runs from the worktree" sh -c "cd '$HO/client/worktrees/h1' && sh .husky/_/pre-commit | grep -q husky-h"
fresh; o="$(osi create client/repos/payments h1 2>&1)"
chk "r11 create again: existing .husky/_ not overwritten" grep -q 'already present' <<<"$o"
fresh; o="$(osi hooks client/worktrees/h2 2>&1)"
chk "r11 hooks WORKTREE: copies into an existing worktree" sh -c "grep -q 'husky: copied 3 file(s)' <<'Y' && test -x '$HO/client/worktrees/h2/.husky/_/h'
$o
Y"
chk "r11 hooks WORKTREE: other company's worktree refused" sh -c "cd '$HO' && ! CLAUDE_COMPANY=hooli '$HI' hooks '$K/tools/worktrees/k1' >/dev/null 2>&1"
chk "r11 hooks WORKTREE: not an Orca worktree refused" sh -c "cd '$HO' && ! CLAUDE_COMPANY=hooli '$HI' hooks client/worktrees/feat-a >/dev/null 2>&1"
rm -rf "$HO/client/worktrees/h1/.husky/_"; ln -s "$HOME/elsewhere" "$HO/client/worktrees/h1/.husky/_"
fresh; o="$(osi create client/repos/payments h1 2>&1)"
chk "r11 create: symlinked .husky/_ target left alone" sh -c "test -z \"\$(ls -A '$HOME/elsewhere')\""
rm -f "$HO/client/worktrees/h1/.husky/_"; git -C "$PY" config --unset core.hooksPath
fresh; o="$(osi create client/repos/payments h1 2>&1)"
chk "r11 create: repo without husky hooksPath: nothing copied" sh -c "! grep -q husky <<'Y' && test ! -e '$HO/client/worktrees/h1/.husky/_'
$o
Y"
o11b="$(APPLY=1 python3 "$S" "${O11[@]}" 2>&1)"
chk "round 11 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$o11b"
APPLY=1 python3 "$S" rollback "$ts11" >/dev/null 2>&1
chk "round 11 rollback restores settings, launcher, map" test "$(snap)" = "$before11"
chk "round 11 rollback removes the stubs and helpers" test -z "$(find "$HOME/.claude/company-bin" -name watchman -o -name orca-session 2>/dev/null)"
git -C "$PY" worktree remove --force "$HO/client/worktrees/h1"; git -C "$PY" worktree remove --force "$HO/client/worktrees/h2"

echo "[round 12: repository allow lists moved into the company settings (--company-allows)]"
CA="$T/allows.json"
cat > "$CA" <<'X'
{"_comment": "repo allow lists, by company and source repository",
 "acme": {"website": ["Read", "Glob", "Grep", "Bash(npm run dev)", "Bash(git status*)", "Bash(ls*)"],
          "shop": ["Bash(pnpm exec *)", "Bash(docker compose -f docker/dev.yml ps)", "mcp__khq__khqctl_wiki_get",
                   "Bash(psql \"postgresql://postgres:postgres@127.0.0.1:54322/postgres\" *)"]},
 "globex": {"backend/core": ["Bash(just :*)", "Bash(ruff :*)", "Bash(git diff:*)"]}}
X
jq '.permissions.ask = ((.permissions.ask // []) + ["Bash(docker*)"])' "$KS" > "$T/k" && mv "$T/k" "$KS"
declare -A al12 dn12; for co in umbrella hooli acme globex initech personal; do f="$(jq -r ".companies.$co.settings" "$MAP")"
  al12[$co]="$(jq -c '.permissions.allow // []' "$f")"; dn12[$co]="$(jq -c '[(.permissions.deny // [])|unique, (.permissions.ask // [])|unique]' "$f")"; done
before12="$(snap)"
o12="$(python3 "$S" --company-allows "$CA" 2>&1)"
chk "round 12 dry run writes nothing" test "$(snap)" = "$before12"
chk "r12 dry run: acme summary" grep -q 'acme: .* allow rule(s) from website, shop' <<<"$o12"
chk "r12 dry run: docker allow reported as shadowed by the ask rule" grep -q 'Bash(docker compose -f docker/dev.yml ps) (from shop) overlaps Bash(docker\*)' <<<"$o12"
chk "r12 dry run: bare Read narrowed, nested companies left out" sh -c "grep -q 'acme: Read (from website) narrowed to the company' <<'Y' && grep -q 'left out (holds another company): .*acme/globex' <<'Y2'
$o12
Y
$o12
Y2"
o12="$(APPLY=1 python3 "$S" --company-allows "$CA" 2>&1)"
ts12="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o12")"
chk "round 12 apply prints rollback ts" test -n "$ts12"
for r in 'Bash(npm run dev)' 'Bash(git status*)' 'Bash(pnpm exec *)' 'mcp__khq__khqctl_wiki_get' 'Bash(psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" *)'; do
  chk "acme allow: $r" jq -e --arg r "$r" '.permissions.allow|index($r)' "$KS"
done
chk "acme: no bare Read/Glob/Grep allow" test "$(jq '[.permissions.allow[]|select(.=="Read" or .=="Glob" or .=="Grep")]|length' "$KS")" = 0
chk "acme: Read narrowed to its own folders (internal, shop, tools)" sh -c "for d in internal shop tools; do jq -e --arg r \"Read(//${PR#/}/acme/\$d/**)\" '.permissions.allow|index(\$r)' '$KS' >/dev/null || exit 1; done"
chk "acme: no Read allow reaches globex, initech or the whole acme folder" test "$(jq --arg g "//${PR#/}/acme/globex" --arg i "//${PR#/}/acme/initech" --arg a "Read(//${PR#/}/acme/**)" '[.permissions.allow[]|select(startswith("Read(" + $g) or startswith("Read(" + $i) or .==$a)]|length' "$KS")" = 0
chk "globex allows: just, ruff, git diff" test "$(jq '[.permissions.allow[]|select(.=="Bash(just :*)" or .=="Bash(ruff :*)" or .=="Bash(git diff:*)")]|length' "$CRS")" = 3
chk "globex: none of acme's rules" test "$(jq '[.permissions.allow[]|select(test("npm run dev|pnpm|mcp__khq|psql"))]|length' "$CRS")" = 0
for co in umbrella hooli initech personal; do f="$(jq -r ".companies.$co.settings" "$MAP")"
  chk "$co: allow list unchanged" test "$(jq -c '.permissions.allow // []' "$f")" = "${al12[$co]}"; done
for co in umbrella hooli acme globex initech personal; do f="$(jq -r ".companies.$co.settings" "$MAP")"
  chk "$co: deny and ask rules unchanged (they still win)" test "$(jq -c '[(.permissions.deny // [])|unique, (.permissions.ask // [])|unique]' "$f")" = "${dn12[$co]}"; done
chk "user: merge denies kept" test "$(cfg "$U" '[.permissions.deny[]|select(.=="Bash(glab mr merge*)" or .=="Bash(gh pr merge*)")]|length')" = 2
o12b="$(APPLY=1 python3 "$S" --company-allows "$CA" 2>&1)"
chk "round 12 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$o12b"
o="$(python3 "$S" 2>&1)"
chk "r12 without the flag: not changed" grep -q 'not changed (no --company-allows)' <<<"$o"
bad12() { printf '{"acme": {"r": [%s]}}' "$2" > "$T/bad.json"; local before o; before="$(snap)"; o="$(python3 "$S" --company-allows "$T/bad.json" 2>&1)"; local rc=$?
  chk "r12 refuses $1" sh -c "test $rc != 0 && test '$(snap)' = '$before' && grep -q -- '--company-allows acme/r' <<'Y'
$o
Y"; }
bad12 "rm" '"Bash(rm -rf:*)"'
bad12 "a bare Bash wildcard" '"Bash(*)"'
bad12 "a bare Bash" '"Bash"'
bad12 "Edit allows" '"Edit(**)"'
bad12 "Write allows" '"Write(**/src/**)"'
bad12 "WebFetch" '"WebFetch"'
bad12 "git push" '"Bash(git push origin*)"'
bad12 "git reset" '"Bash(git reset:*)"'
bad12 "gh pr merge" '"Bash(gh pr merge 1)"'
bad12 "glab mr merge" '"Bash(glab mr merge*)"'
bad12 "a word prefix of a refused command (git *)" '"Bash(git *)"'
bad12 "aws" '"Bash(aws s3 ls)"'
bad12 "kubectl" '"Bash(kubectl get pods)"'
bad12 "curl" '"Bash(curl https://x)"'
bad12 "sudo" '"Bash(sudo ls)"'
bad12 "a shell" '"Bash(bash -c x)"'
bad12 "shell operators" '"Bash(npm run x && curl y)"'
bad12 "an MCP wildcard" '"mcp__khq__*"'
bad12 "a leading wildcard" '"Bash(* --version)"'
printf '{"nope": {"r": ["Bash(ls)"]}}' > "$T/bad.json"
chk "r12 refuses a company not in the map" sh -c "! python3 '$S' --company-allows '$T/bad.json' >/dev/null 2>&1"
printf '{"acme": ["Bash(ls)"]}' > "$T/bad.json"
chk "r12 refuses a list without source repositories" sh -c "! python3 '$S' --company-allows '$T/bad.json' >/dev/null 2>&1"
APPLY=1 python3 "$S" rollback "$ts12" >/dev/null 2>&1
chk "round 12 rollback restores the settings" test "$(snap)" = "$before12"
chk "example allows file is valid and passes the checks" sh -c "cd '$T' && python3 '$S' --company-allows '$R/examples/company-allows.example.json' >/dev/null 2>&1"

echo "[round 12: guard denies for rm -rf and git reset --hard (--guard-denies)]"
jq '.permissions.ask = ((.permissions.ask // []) + ["Bash(git push --force*)"]) | .permissions.deny = ((.permissions.deny // []) + ["Bash(rm -rf*)"])' "$CS" > "$T/c" && mv "$T/c" "$CS"
declare -A gd0 gr0 gk0; GCOS="umbrella hooli acme globex initech personal"
for co in $GCOS; do f="$(jq -r ".companies.$co.settings" "$MAP")"
  gd0[$co]="$(jq -c '.permissions.deny // []' "$f")"; gk0[$co]="$(jq -c '.permissions.ask // []' "$f")"; gr0[$co]="$(jq -cS 'del(.permissions.deny)' "$f")"; done
uh0="$(jq -cS . "$U")"
beforeg="$(snap)"
og="$(python3 "$S" --guard-denies --guard-skip initech 2>&1)"
chk "guard dry run writes nothing" test "$(snap)" = "$beforeg"
chk "guard dry run reports initech left out" grep -q 'initech: left out (--guard-skip)' <<<"$og"
chk "guard dry run: umbrella already had one of the rules" grep -q 'umbrella: 12 new deny rule(s) of 13' <<<"$og"
og="$(APPLY=1 python3 "$S" --guard-denies --guard-skip initech 2>&1)"
tsg="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$og")"
chk "guard apply prints rollback ts" test -n "$tsg"
GW='["Bash(rm -rf*)","Bash(rm -fr*)","Bash(rm -Rf*)","Bash(rm -fR*)","Bash(rm -r -f*)","Bash(rm -f -r*)","Bash(rm -R -f*)","Bash(rm -f -R*)","Bash(rm --recursive --force*)","Bash(rm --force --recursive*)","Bash(rm -r --force*)","Bash(rm --recursive -f*)","Bash(git reset --hard*)"]'
for co in $GCOS; do f="$(jq -r ".companies.$co.settings" "$MAP")"
  if [ "$co" = initech ]; then
    chk "initech (skipped): settings unchanged" test "$(jq -c '.permissions.deny // []' "$f")" = "${gd0[$co]}"
    continue
  fi
  chk "$co: every guard deny present" jq -e --argjson g "$GW" '(.permissions.deny // []) as $d | all($g[]; IN($d[]))' "$f"
  chk "$co: every earlier deny kept, only guard rules added" jq -e --argjson o "${gd0[$co]}" --argjson g "$GW" '.permissions.deny as $d | all($o[]; IN($d[])) and ((($d - $o) - $g) == [])' "$f"
  chk "$co: asks unchanged" test "$(jq -c '.permissions.ask // []' "$f")" = "${gk0[$co]}"
  chk "$co: nothing else in the settings changed" test "$(jq -cS 'del(.permissions.deny)' "$f")" = "${gr0[$co]}"
done
chk "user settings unchanged by --guard-denies" test "$(jq -cS . "$U")" = "$uh0"
gm() { jq -r '.permissions.deny[]|select(startswith("Bash(rm ") or startswith("Bash(git reset"))|.[5:-1]' "$KS" | while IFS= read -r pat; do
  # shellcheck disable=SC2053  # glob match on purpose, like Claude's prefix wildcards
  [[ "$1" == $pat ]] && { echo hit; break; }; done; }
for c in "rm -rf node_modules" "rm -rf" "rm -fr dist" "rm -Rf build" "rm -fR x" "rm -r -f x" "rm -f -r x" "rm --recursive --force x" "rm -r --force x" "git reset --hard" "git reset --hard HEAD~1"; do
  chk "acme denies: $c" test "$(gm "$c")" = hit; done
for c in "rm file.txt" "rm -f file.txt" "rm -r emptydir" "git reset --soft HEAD~1" "git reset HEAD file"; do
  chk "acme still allows (no guard match): $c" test -z "$(gm "$c")"; done
og2="$(APPLY=1 python3 "$S" --guard-denies --guard-skip initech 2>&1)"
chk "guard second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$og2"
chk "guard: unknown --guard-skip company refused" sh -c "! python3 '$S' --guard-denies --guard-skip nope >/dev/null 2>&1"
o="$(python3 "$S" 2>&1)"
chk "guard without the flag: not changed" grep -q 'not changed (no --guard-denies)' <<<"$o"
APPLY=1 python3 "$S" rollback "$tsg" >/dev/null 2>&1
chk "guard rollback restores the settings" test "$(snap)" = "$beforeg"
echo "[ci-guard: hook error IndexError and r10 false prompts]"
# reason helper: full hook JSON. map "-" means omit argv[1].
ci_json() {  # ci_json <cwd> <command> [settings] [map|-]
  local map="${4:-$MAP}" args; args=("$H")
  if [ "$map" != "-" ]; then args+=("$map"); fi
  jq -nc --arg c "$1" --arg x "$2" '{tool_name:"Bash",cwd:$c,tool_input:{command:$x}}' \
    | CLAUDE_COMPANY_SETTINGS="${3:-}" python3 "${args[@]}"; }
ci_reason() { local o; o="$(ci_json "$@")"; [ -z "$o" ] && echo none || jq -r .hookSpecificOutput.permissionDecisionReason <<<"$o"; }
# gh workflow run deploy.yml must ask with the repo reason, never "hook error (IndexError)"
wr="$(ci_reason "$K/tools/repos/cli" 'gh workflow run deploy.yml' "$KS")"
chk "gh workflow run deploy.yml asks with a ci-guard repo reason" sh -c "printf '%s\n' \"\$1\" | grep -q '^ci-guard: ' && printf '%s\n' \"\$1\" | grep -q 'no_prompt_repos\|no git repository\|not in a company' && ! printf '%s\n' \"\$1\" | grep -q 'hook error'" -- "$wr"
# argv[1] omitted: fall back to ~/.claude/company-map.json (this test home)
wr2="$(ci_json "$K/tools/repos/cli" 'gh workflow run deploy.yml' "$KS" - | jq -r .hookSpecificOutput.permissionDecisionReason)"
chk "gh workflow run deploy.yml with no argv still uses the default map" sh -c "printf '%s\n' \"\$1\" | grep -q '^ci-guard: ' && ! printf '%s\n' \"\$1\" | grep -q 'hook error'" -- "$wr2"
# no argv and no default map: a clear missing-map reason, not IndexError
mkdir -p "$T/empty-home"
wr3="$(jq -nc --arg c "$T/empty-home" --arg x 'gh workflow run deploy.yml' '{tool_name:"Bash",cwd:$c,tool_input:{command:$x}}' | env -u COMPANY_ISOLATION_MAP -u CLAUDE_COMPANY_SETTINGS HOME="$T/empty-home" python3 "$H")"
chk "missing map asks 'company map path missing', not IndexError" sh -c "printf '%s\n' \"\$1\" | jq -r .hookSpecificOutput.permissionDecision | grep -qx ask && printf '%s\n' \"\$1\" | jq -r .hookSpecificOutput.permissionDecisionReason | grep -q 'company map path missing' && ! printf '%s\n' \"\$1\" | grep -q 'hook error'" -- "$wr3"

# the three false prompts that must stay silent
while IFS= read -r c; do
  chk "no prompt (r13): $c" test "$(ci "$HO" "$c" "$IS")" = none
done <<'X'
B=.claude/skills/crisol-feat/bin; $B/crisol-tasks list --help 2>&1
python3 - <<'EOF'
p='docs/ready-to-pr.html'
s=open(p).read().replace('x','<code>gh pr create --base develop</code>')
open(p,'w').write(s)
EOF
sh -c 'gh pr list -R $REPO'
sh -c "gh run list -L $N"
X
# sh -c whose script is itself a variable, or that starts CI, still asks
while IFS= read -r c; do
  chk "still asks (r13 sh -c): $c" test "$(ci "$HO" "$c" "$IS")" = ask
done <<'X'
sh -c "$CMD"
bash -c "$CMD"; gh run list
sh -c 'gh workflow run $WF'
X

echo "[unwrite: Write(path) becomes Edit(path), duplicates dropped]"
chk "unwrite converts Write to Edit and drops the Edit(./.env) duplicate" python3 - "$S" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("sf", sys.argv[1])
mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
new, conv = mod.unwrite([
    "Write(./.env)", "Write(./.env.*)", "Edit(./.env)", "Read(./.env)",
    "Write(**/docs/ai/features/*/state.json)",
    "Bash(rm -rf*)",
])
assert new == ["Edit(./.env)", "Edit(./.env.*)", "Read(./.env)",
               "Edit(**/docs/ai/features/*/state.json)", "Bash(rm -rf*)"], new
assert conv == ["Write(./.env)", "Write(./.env.*)", "Write(**/docs/ai/features/*/state.json)"], conv
PY


echo "[round 13: scoped settings/.envrc globs, golangci-lint cache, public env helpers]"
chk "public_env_deny flags wildcards only, not per-path --env-reads rules" python3 - "$S" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("sf", sys.argv[1])
mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
assert mod.env_wild("Read(**/.env.*)")
assert mod.env_wild("Edit(//**/.env.*)")
assert mod.env_wild("Read(./.env.*)")
assert not mod.env_wild("Edit(**/.env)")
assert not mod.env_wild("Edit(//tmp/foo/.env.production)")
assert mod.public_env_deny("Edit(**/.env.development)")
assert mod.public_env_deny("Read(**/.env.production)")
assert mod.public_env_deny("Edit(**/.env.example)")
assert not mod.public_env_deny("Edit(**/.env)")
assert not mod.public_env_deny("Edit(//home/x/website/.env.production)")
assert not mod.public_env_deny("Read(//home/x/website/.env.example)")
assert mod.is_broad_plant("Edit(//**/.envrc)")
assert not mod.is_folder_plant("Edit(//**/.envrc)")
assert mod.is_folder_plant("Edit(~/Documents/projects.nosync/acme/.envrc)")
PY
jq '.permissions.deny += ["Edit(//**/.claude/settings*.json)","Edit(//**/.envrc)","Edit(**/.claude/settings*.json)"]' "$U" > "$T/u" && mv "$T/u" "$U"
jq '.permissions.deny += ["Edit(//**/.envrc)"]' "$KS" > "$T/k" && mv "$T/k" "$KS"
mkdir -p "$K/shop/repos/web/node_modules/ethereum-bloom-filters/.idea" "$K/shop/repos/web/node_modules/some-dep/.claude"
printf 'x\n' > "$K/shop/repos/web/node_modules/ethereum-bloom-filters/.idea/misc.iml"
printf '{}\n' > "$K/shop/repos/web/node_modules/some-dep/.claude/settings.local.json"
# A deep .bun-cache tree that the old depth-3 walk turned into thousands of user-settings rules.
bash -c 'for i in $(seq 1 40); do mkdir -p "$0/.bun-cache/pkg$i/nested/build"; done' "$K/shop/repos/web"
mkdir -p "$K/aula"; printf 'export AULA=1\n' > "$K/aula/.envrc"
O13=(--scope-guard-globs --golangci-cache)
envrc13="$(cat "$K/.envrc" "$HO/.envrc" "$K/aula/.envrc" | cksum)"
before13="$(snap)"
o13d="$(python3 "$S" "${O13[@]}" 2>&1)"
chk "round 13 dry run writes nothing" test "$(snap)" = "$before13"
chk "round 13 dry run does not edit any .envrc" bash -c '! grep -E "^~ .*\.envrc$" <<<"$1"' _ "$o13d"
o13="$(APPLY=1 python3 "$S" "${O13[@]}" 2>&1)"
ts13="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o13")"
chk "round 13 apply prints rollback ts" test -n "$ts13"
chk "round 13 apply does not edit any .envrc" bash -c '! grep -E "^~ .*\.envrc$" <<<"$1"' _ "$o13"
chk "company .envrc files unchanged (no GOLANGCI_LINT_CACHE export)" sh -c "test \"\$(cat '$K/.envrc' '$HO/.envrc' '$K/aula/.envrc' | cksum)\" = '$envrc13' && ! grep -q GOLANGCI_LINT_CACHE '$K/.envrc' '$HO/.envrc' '$K/aula/.envrc'"
chk "user: broad settings/.envrc globs removed" test "$(cfg "$U" '[.permissions.deny[]|select(.=="Edit(//**/.claude/settings*.json)" or .=="Edit(//**/.envrc)" or .=="Edit(**/.claude/settings*.json)")]|length')" = 0
chk "acme company: broad .envrc glob removed" test "$(cfg "$KS" '[.permissions.deny[]|select(.=="Edit(//**/.envrc)")]|length')" = 0
chk "user: scoped settings deny at the acme company folder" jq -e '.permissions.deny|index("Edit(~/Documents/projects.nosync/acme/.claude/settings*.json)")' "$U"
chk "user: scoped .envrc deny at the acme company folder" jq -e '.permissions.deny|index("Edit(~/Documents/projects.nosync/acme/.envrc)")' "$U"
chk "user: scoped settings deny at a checkout" jq -e '.permissions.deny|index("Edit(~/Documents/projects.nosync/acme/shop/repos/web/.claude/settings*.json)")' "$U"
chk "user: scoped .envrc deny at a nested plant file (aula)" jq -e '.permissions.deny|index("Edit(~/Documents/projects.nosync/acme/aula/.envrc)")' "$U"
chk "user: no scoped plant rule under node_modules, the pnpm store, or tmp" test "$(jq '[.permissions.deny[]|select(test("node_modules|\\.pnpm|/tmp/|pnpm-store"))]|length' "$U")" = 0
chk "user: no plant-file deny under .bun-cache" test "$(jq '[.permissions.deny[]|select(test("\\.bun-cache"))]|length' "$U")" = 0
chk "user: plant-file Edit rules stay bounded" test "$(jq '[.permissions.deny[]|select(test("settings\\*\\.json\\)$|\\.envrc\\)$"))]|length' "$U")" -le 200
chk "launcher exports GOLANGCI_LINT_CACHE with local -x" grep -q 'local -x GOLANGCI_LINT_CACHE="$HOME/.cache/company-isolation/$co/golangci-lint"' "$HOME/.claude/company-launch.zsh"
chk "claude-investigate unsets GOLANGCI_LINT_CACHE" grep -q -- '-u GOLANGCI_LINT_CACHE' "$HOME/.claude/company-launch.zsh"
for co in umbrella hooli acme globex initech personal; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"
  chk "$co: golangci-lint cache on allowWrite" jq -e --arg p "~/.cache/company-isolation/$co/golangci-lint" '.sandbox.filesystem.allowWrite|index($p)' "$f"
  d="$HOME/.cache/company-isolation/$co/golangci-lint"
  chk "$co: golangci-lint cache dir created 0700" test "$(stat -c %a "$d" 2>/dev/null || stat -f %Lp "$d")" = 700
done
o13b="$(APPLY=1 python3 "$S" "${O13[@]}" 2>&1)"
chk "round 13 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$o13b"
APPLY=1 python3 "$S" rollback "$ts13" >/dev/null 2>&1
chk "round 13 rollback restores settings" test "$(snap)" = "$before13"
o13n="$(python3 "$S" --scope-guard-globs --golangci-cache --no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate 2>&1)"
chk "narrowed --golangci-cache dry run writes nothing" test "$(snap)" = "$before13"
chk "narrowed --golangci-cache plan does not edit any .envrc" bash -c '! grep -E "^~ .*\.envrc$" <<<"$1"' _ "$o13n"
chk "narrowed --golangci-cache plan still updates the launcher" grep -q 'company-launch.zsh' <<<"$o13n"
rm -rf "$K/aula" "$K/shop/repos/web/.bun-cache"



echo "[round 14 cryptospace-core-pytest]"
CS="$P/cryptospace"
mkdir -p "$CS/.claude"
echo '{"sandbox":{"network":{"allowedDomains":["gitlab.com"]}}}' > "$CS/.claude/settings.json"
jq --arg P "$P" '.companies.cryptospace={roots:[$P+"/cryptospace"],settings:($P+"/cryptospace/.claude/settings.json")}' "$MAP" > "$T/map14" && mv "$T/map14" "$MAP"
mkdir -p "$T/bin14"
printf '#!/bin/sh\nexit 0\n' > "$T/bin14/docker"
chmod 755 "$T/bin14/docker"
O14=(--company cryptospace --cryptospace-core-pytest --helper-python "$(command -v python3)" --docker-bin "$T/bin14/docker" --git-bin "$(command -v git)"
     --no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate)
before14="$(snap)"
o14d="$(python3 "$S" "${O14[@]}" 2>&1)"
chk "round 14 dry run writes nothing" test "$(snap)" = "$before14"
chk "round 14 dry run mentions core-pytest" grep -q 'core-pytest' <<<"$o14d"
o14="$(APPLY=1 python3 "$S" "${O14[@]}" 2>&1)"
ts14="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o14")"
chk "round 14 apply prints rollback ts" test -n "$ts14"
H14="$HOME/.claude/company-bin/cryptospace/core-pytest"
chk "core-pytest installed mode 555" sh -c "test -f '$H14' && test \"\$(stat -c %a '$H14' 2>/dev/null || stat -f %Lp '$H14')\" = 555"
chk "core-pytest placeholders filled" sh -c "! grep -q '@[A-Z_]*@' '$H14'"
chk "core-pytest shebang is helper-python" sh -c "head -1 '$H14' | grep -q \"$(command -v python3)\""
CSS="$CS/.claude/settings.json"
chk "cryptospace: excludedCommands exact helper path and path *" test "$(cfg "$CSS" '.sandbox.excludedCommands')" = "[\"$H14\",\"$H14 *\"]"
chk "cryptospace: ask for helper path and bare name" sh -c "jq -e --arg h \"Bash($H14*)\" '.permissions.ask|index(\$h) and index(\"Bash(core-pytest*)\")' '$CSS'"
chk "cryptospace: Edit deny on company-bin" jq -e '.permissions.deny|index("Edit(~/.claude/company-bin/**)")' "$CSS"
chk "cryptospace: Read deny for cookiecutter .envs" jq -e '.permissions.deny|index("Read(**/.envs/**)")' "$CSS"
chk "cryptospace: Edit deny for cookiecutter .envs" jq -e '.permissions.deny|index("Edit(**/.envs/**)")' "$CSS"
chk "cryptospace: denyWrite on company-bin" jq -e '.sandbox.filesystem.denyWrite|index("~/.claude/company-bin")' "$CSS"
chk "acme: no core-pytest excludedCommands" sh -c "! jq -e '.sandbox.excludedCommands[]?|select(contains(\"core-pytest\"))' '$KS'"
chk "launcher puts company-bin on PATH" grep -q 'company-bin/$co' "$HOME/.claude/company-launch.zsh"
chk "round 14 report names the helper" grep -q 'cryptospace core-pytest' <<<"$o14"
o14b="$(APPLY=1 python3 "$S" "${O14[@]}" 2>&1)"
chk "round 14 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$o14b"
# flag without cryptospace selected
o14s="$(python3 "$S" --company acme --cryptospace-core-pytest --helper-python "$(command -v python3)" --docker-bin "$T/bin14/docker" --git-bin "$(command -v git)" --no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate 2>&1)"
chk "round 14 --company acme skips install" grep -q 'cryptospace not selected' <<<"$o14s"
APPLY=1 python3 "$S" rollback "$ts14" >/dev/null 2>&1
chk "round 14 rollback restores settings" test "$(snap)" = "$before14"
chk "round 14 rollback removes helper" test ! -e "$H14"

echo "[ops role (round 15)]"
EG="$HOME/.company-env/globex"; mkdir -p "$EG" "$HOME/.company-env/personal"
for n in kubeconfig aws-credentials gitlab-token kubeconfig-readonly; do printf 'x\n' > "$EG/$n"; done
printf '[profile personal-ro]\nsso_role_name = ReadOnlyAccess\nregion = eu-west-1\n[profile personal-admin]\nsso_role_name = AdministratorAccess\n' > "$HOME/.company-env/personal/aws-config-readonly"
jq -n '{_comment:"pointers only",
  globex:{kube:{kubeconfig:"kubeconfig-readonly",context:"globex-ro",api_hosts:["k8s.globex.example"]}},
  personal:{aws:{profile:"personal-ro",config:"aws-config-readonly",hosts:["*.amazonaws.com"]}},
  acme:{}}' > "$T/ops.json"
jq '.permissions.deny += ["Bash(kubectl *)","Bash(aws *)"] | .hooks.PreToolUse = [{matcher:"Bash",hooks:[{type:"command",command:"true"}]}]' "$C/.claude/settings.json" > "$T/gx" && cat "$T/gx" > "$C/.claude/settings.json"
OR=(--ops-role --ops-config "$T/ops.json" --kubectl-bin /usr/bin/true --direnv-bin "" --helper-python "$(command -v python3)")
beforeo="$(snap)"
od="$(python3 "$S" "${OR[@]}" 2>&1)"; echo "$od" > "$T/ops-dry.log"
chk "ops dry run: writes nothing" test "$(snap)" = "$beforeo"
chk "ops dry run: reports globex kube pointer and opening command" sh -c "grep -q 'globex: .*ops-claude; .*kubernetes pointer .*kubeconfig-readonly (globex-ro)' '$T/ops-dry.log' && grep -q 'orca terminal create --worktree path:<abs> --title ops --command' '$T/ops-dry.log'"
oa="$(APPLY=1 python3 "$S" "${OR[@]}" 2>&1)"; tso="$(sed -n 's/.*rollback \([0-9T-]*\).*/\1/p' <<<"$oa" | head -1)"
chk "ops apply: rollback ts recorded" test -n "$tso"
OB="$HOME/.claude/company-bin"
for co in globex personal acme; do
  chk "$co: ops-claude 555" test "$(stat -c %a "$OB/$co/ops-claude")" = 555
done
for co in umbrella hooli initech; do chk "$co: no ops-claude (not in --ops-config)" test ! -e "$OB/$co/ops-claude"; done
GO="$C/.claude/ops-settings.json"; PO="$PE/.claude/ops-settings.json"; AO="$K/.claude/ops-settings.json"
chk "ops settings 444" test "$(stat -c %a "$GO")" = 444
chk "ops guard 555, role 444" sh -c "test \"\$(stat -c %a '$OB/globex/ops/ops-guard.py')\" = 555 && test \"\$(stat -c %a '$OB/globex/ops/ops.md')\" = 444"
chk "role file names the company" grep -q '^# Ops role (globex)' "$OB/globex/ops/ops.md"
chk "ops settings: no Write(...) rule anywhere (Edit denies only)" sh -c "for f in '$GO' '$PO' '$AO' '$C/.claude/settings.json'; do jq -e '[..|strings|select(startswith(\"Write(\"))]|length==0' \"\$f\" >/dev/null || exit 1; done"
chk "globex ops: allow is exactly the read-only kubectl list" jq -e '.permissions.allow==["Bash(kubectl get *)","Bash(kubectl describe *)","Bash(kubectl logs *)","Bash(kubectl top *)","Bash(kubectl version*)","Bash(kubectl api-resources*)","Bash(kubectl-ro)","Bash(kubectl-ro *)"]' "$GO"
chk "acme ops: no allows (no kube, no aws)" jq -e '.permissions.allow==[]' "$AO"
chk "personal ops: aws read allows, no kubectl allows" jq -e '(.permissions.allow|index("Bash(aws * describe-*)")) and ([.permissions.allow[]|select(startswith("Bash(kubectl"))]|length==0)' "$PO"
for r in 'Bash(kubectl delete*)' 'Bash(kubectl * delete *)' 'Bash(kubectl exec*)' 'Bash(kubectl apply*)' 'Bash(kubectl scale*)' 'Bash(kubectl patch*)' 'Bash(kubectl edit*)' 'Bash(kubectl get secret*)' 'Bash(kubectl * get secret*)' 'Bash(kubectl * --kubeconfig*)' 'Bash(aws secretsmanager get-secret-value*)' 'Bash(aws ssm get-parameter*)' 'Bash(aws * --profile*)' 'Bash(git push*)' 'Bash(git merge*)' 'Bash(gh pr merge*)' 'Bash(glab mr merge*)'; do
  chk "globex ops denies $r" jq -e --arg r "$r" '.permissions.deny|index($r)' "$GO"
done
chk "globex ops: company kubectl deny lifted (kube on), aws deny kept (aws off)" sh -c "jq -e '.permissions.deny|index(\"Bash(kubectl *)\")|not' '$GO' && jq -e '.permissions.deny|index(\"Bash(aws *)\")' '$GO'"
chk "globex company settings keep Bash(kubectl *)" jq -e '.permissions.deny|index("Bash(kubectl *)")' "$C/.claude/settings.json"
chk "personal ops: company aws deny lifted" sh -c "jq -e '.permissions.deny|map(select(startswith(\"Bash(aws\")))|index(\"Bash(aws *)\")|not' '$PO'"
chk "globex ops: other company denies kept" sh -c "jq -r '.permissions.deny[]|select(startswith(\"Bash(kubectl\")|not)' '$C/.claude/settings.json' | while read -r x; do jq -e --arg x \"\$x\" '.permissions.deny|index(\$x)' '$GO' >/dev/null || exit 1; done"
chk "globex ops: asks kept" sh -c "test \"\$(jq -c '.permissions.ask' '$GO')\" = \"\$(jq -c '.permissions.ask' '$C/.claude/settings.json')\""
chk "globex ops: admin credential files Read-denied, read-only kubeconfig not" jq -e '(.permissions.deny|index("Read(~/.company-env/globex/kubeconfig)") and index("Read(~/.company-env/globex/aws-credentials)") and index("Read(~/.company-env/globex/gitlab-token)") and index("Edit(~/.company-env/globex/**)") and index("Read(~/.aws/**)") and index("Read(~/.kube/**)")) and (.permissions.deny|index("Read(~/.company-env/globex/kubeconfig-readonly)")|not)' "$GO"
chk "globex ops: sandbox closes the env folder, reopens only the pointer" jq -e '(.sandbox.filesystem.denyRead|index("~/.company-env/globex") and index("~/.aws") and index("~/.kube")) and (.sandbox.filesystem.allowRead|index("~/.company-env/globex/kubeconfig-readonly")) and ([.sandbox.filesystem.allowRead[]|select(.=="~/.company-env/globex")]|length==0)' "$GO"
chk "globex ops: API host allowed on the network" jq -e '.sandbox.network.allowedDomains|index("k8s.globex.example")' "$GO"
chk "globex ops: ops files Edit-denied and denyWrite" jq -e '(.permissions.deny|index("Edit(~/Documents/projects.nosync/acme/globex/.claude/ops-settings.json)")) and (.sandbox.filesystem.denyWrite|index("~/.claude/company-bin/globex/ops"))' "$GO"
chk "globex company settings protect the ops settings" jq -e '(.permissions.deny|index("Edit(~/Documents/projects.nosync/acme/globex/.claude/ops-settings.json)")) and (.sandbox.filesystem.denyWrite|index("~/Documents/projects.nosync/acme/globex/.claude/ops-settings.json"))' "$C/.claude/settings.json"
chk "globex ops: ops-guard hook added, company hooks kept" sh -c "jq -e '[.hooks.PreToolUse[].hooks[].command|select(test(\"ops-guard.py\\\" globex\$\"))]|length==1' '$GO' && test \"\$(jq -c '.hooks.PreToolUse' '$C/.claude/settings.json')\" = \"\$(jq -c '.hooks.PreToolUse[:-1]' '$GO')\""
chk "globex ops: defaultMode acceptEdits" jq -e '.permissions.defaultMode=="acceptEdits"' "$GO"
chk "globex: kubectl-ro pinned to the read-only kubeconfig" sh -c "grep -q 'KCFG=\"$EG/kubeconfig-readonly\"' '$OB/globex/ops/kubectl-ro' && grep -q 'KCTX=\"globex-ro\"' '$OB/globex/ops/kubectl-ro' && test \"\$(stat -c %a '$OB/globex/ops/kubectl-ro')\" = 555"
chk "acme: no kubectl-ro (no kube pointer)" test ! -e "$OB/acme/ops/kubectl-ro"
chk "ops-claude: zsh -n" zsh -n "$OB/globex/ops-claude"
mkdir -p "$C/repos/backend/core/wt"
chk "ops-claude dry run in globex: ready, kube on, aws off" sh -c "cd '$C/repos/backend/core/wt' && GH_TOKEN=s3cret '$OB/globex/ops-claude' --ops-dry-run > '$T/odr' && grep -q 'ready:     yes' '$T/odr' && grep -q 'kubernetes: on' '$T/odr' && grep -q 'aws:       off' '$T/odr' && ! grep -q s3cret '$T/odr'"
chk "ops-claude dry run outside globex: not ready, non-zero" sh -c "cd '$HOME/elsewhere' && ! '$OB/globex/ops-claude' --ops-dry-run | grep -q 'ready:     yes'"
chk "ops-claude refuses to start outside globex" sh -c "cd '$K' && ! '$OB/globex/ops-claude' 2>/dev/null"
printf '#!/bin/sh\nprintf "ARGS %%s\\n" "$@"\nenv | grep -E "^(CLAUDE_COMPANY=|CLAUDE_COMPANY_SETTINGS=|CLAUDE_OPS_ROLE=|KUBECONFIG=|AWS_|GH_TOKEN=|GITLAB_TOKEN=)" | sort\n' > "$HOME/bin/claude"; chmod 755 "$HOME/bin/claude"
(cd "$C/repos/backend/core/wt" && PATH="$HOME/bin:$PATH" GH_TOKEN=s3cret GITLAB_TOKEN=s3cret AWS_PROFILE=admin KUBECONFIG="$EG/kubeconfig" "$OB/globex/ops-claude" -p hi > "$T/orun" 2>&1)
chk "ops-claude run: acceptEdits + role prompt + extra args" sh -c "grep -qx 'ARGS acceptEdits' '$T/orun' && grep -qx 'ARGS --append-system-prompt' '$T/orun' && grep -qx 'ARGS # Ops role (globex)' '$T/orun' && grep -qx 'ARGS hi' '$T/orun'"
chk "ops-claude run: through the launcher with the ops settings" sh -c "grep -qx 'CLAUDE_COMPANY=globex' '$T/orun' && grep -qx 'ARGS $GO' '$T/orun'"
chk "ops-claude run: tokens dropped, kube pinned to the read-only file, AWS files closed" sh -c "! grep -q s3cret '$T/orun' && grep -qx 'KUBECONFIG=$EG/kubeconfig-readonly' '$T/orun' && grep -qx 'AWS_SHARED_CREDENTIALS_FILE=/dev/null' '$T/orun' && ! grep -q 'AWS_PROFILE=' '$T/orun'"
mkdir -p "$PE/hobby/wt"
(cd "$PE/hobby/wt" && PATH="$HOME/bin:$PATH" AWS_PROFILE=personal-admin "$OB/personal/ops-claude" > "$T/prun" 2>&1)
chk "personal ops-claude: AWS pinned to the read-only profile and config" sh -c "grep -qx 'AWS_PROFILE=personal-ro' '$T/prun' && grep -qx 'AWS_CONFIG_FILE=$HOME/.company-env/personal/aws-config-readonly' '$T/prun' && grep -qx 'KUBECONFIG=/dev/null' '$T/prun'"
chk "ops-claude --version goes through the launcher" sh -c "cd '$C/repos/backend/core/wt' && PATH='$HOME/bin:$PATH' '$OB/globex/ops-claude' --version | grep -qx 'ARGS --version'"
oa2="$(APPLY=1 python3 "$S" "${OR[@]}" 2>&1)"
chk "ops second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$oa2"
refuse() { jq -n "$1" > "$T/opsbad.json"; ! python3 "$S" --ops-role --ops-config "$T/opsbad.json" >/dev/null 2>&1; }
chk "ops refuses the full company kubeconfig" refuse '{globex:{kube:{kubeconfig:"kubeconfig",context:"x"}}}'
chk "ops refuses a kubeconfig path outside the env folder" refuse '{globex:{kube:{kubeconfig:"../x",context:"x"}}}'
chk "ops refuses an admin AWS role" refuse '{personal:{aws:{profile:"personal-admin",config:"aws-config-readonly"}}}'
chk "ops refuses unknown keys" refuse '{globex:{kube:{kubeconfig:"k",context:"x",token:"t"}}}'
chk "ops refuses an unknown company" refuse '{nope:{}}'
chk "--ops-role needs --ops-config" sh -c "! python3 '$S' --ops-role >/dev/null 2>&1"
o="$(python3 "$S" 2>&1)"
chk "ops without the flag: not changed" grep -q 'not changed (no --ops-role)' <<<"$o"
APPLY=1 python3 "$S" rollback "$tso" >/dev/null 2>&1
chk "ops rollback restores the settings" test "$(snap)" = "$beforeo"
chk "ops rollback removes ops-claude and the ops settings" sh -c "test ! -e '$OB/globex/ops-claude' && test ! -e '$GO'"
printf '#!/bin/sh\nenv | grep -E "^(GIT_CONFIG_(COUNT|KEY_|VALUE_)|CLAUDE_COMPANY=|GH_CONFIG_DIR=|PATH=)" | sort\n' > "$HOME/bin/claude"; chmod 755 "$HOME/bin/claude"

echo "[ops role, narrowed install (every --no-* flag, ops only)]"
NO=(--no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate)
fsnap() { find "$HOME" "$T/real" -type f ! -path '*/session-fixes/*' ! -name '*.bak-sessfix-*' ! -path "$T/real/.cache/*" -print0 2>/dev/null | sort -z | xargs -0 cksum 2>/dev/null | sed "s#$T/real#\$HOME#" | sort -u; }
fsnap > "$T/fs-before"
cp "$C/.claude/settings.json" "$T/gx-before.json"
on="$(APPLY=1 python3 "$S" "${NO[@]}" --company globex --company personal --company acme "${OR[@]}" 2>&1)"
tsn="$(sed -n 's/.*rollback \([0-9T-]*\).*/\1/p' <<<"$on" | head -1)"
fsnap > "$T/fs-after"
changed="$(diff <(awk '{print $3}' "$T/fs-before" | sort) <(awk '{print $3}' "$T/fs-after" | sort) | grep '^[<>]' | sed 's/^[<>] //' | sort -u)
$(join -j 3 <(sort -k3 "$T/fs-before") <(sort -k3 "$T/fs-after") 2>/dev/null | awk '$2!=$4 || $3!=$5 {print $1}')"
printf '%s\n' "$changed" | grep -v '^$' > "$T/changed"
chk "narrowed: rollback ts recorded" test -n "$tsn"
chk "narrowed: only ops files and the 3 company settings changed" sh -c "! grep -vE '/company-bin/(globex|personal|acme)/(ops-claude|ops/)|/(acme|acme/globex|personal)/\.claude/(ops-settings|settings)\.json$' '$T/changed'"
chk "narrowed: globex company settings only gain the ops-settings Edit deny and denyWrite" sh -c "test \"\$(jq -S 'del(.permissions.deny[]|select(.==\"Edit(~/Documents/projects.nosync/acme/globex/.claude/ops-settings.json)\")) | del(.sandbox.filesystem.denyWrite[]|select(.==\"~/Documents/projects.nosync/acme/globex/.claude/ops-settings.json\"))' '$C/.claude/settings.json')\" = \"\$(jq -S . '$T/gx-before.json')\""
chk "narrowed: user settings, launcher, hooks, gitconfigs, map untouched" sh -c "! grep -qE '^\\\$HOME/\\.claude/settings\\.json$|company-launch|/hooks/|\\.gitconfig$|company-map' '$T/changed'"
chk "narrowed: something changed (the check above is not vacuous)" test -s "$T/changed"
chk "narrowed: ops-claude installed" test -x "$OB/globex/ops-claude"
chk "narrowed: no umbrella/hooli/initech ops files" sh -c "! grep -qE 'umbrella|hooli|initech' '$T/changed'"
cp "$T/changed" "$T/changed-narrowed"
APPLY=1 python3 "$S" rollback "$tsn" >/dev/null 2>&1
fsnap > "$T/fs-rb"
chk "narrowed rollback: file tree back to before" diff <(awk '{print $1,$3}' "$T/fs-before") <(awk '{print $1,$3}' "$T/fs-rb")
echo "[round 16 cryptospace-core-just]"
NARROW=(--no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate)
O16=(--company cryptospace --cryptospace-core-just --helper-python "$(command -v python3)" --docker-bin "$T/bin14/docker" --git-bin "$(command -v git)" "${NARROW[@]}")
before16="$(snap)"
us16="$(cat "$HOME/.claude/settings.json")"; ks16="$(cat "$KS")"; cs16="$(cfg "$CSS" .)"
o16d="$(python3 "$S" "${O16[@]}" 2>&1)"
chk "round 16 dry run writes nothing" test "$(snap)" = "$before16"
chk "round 16 dry run names core-just" grep -q 'core-just' <<<"$o16d"
o16="$(APPLY=1 python3 "$S" "${O16[@]}" 2>&1)"
ts16="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o16")"
chk "round 16 apply prints rollback ts" test -n "$ts16"
H16="$HOME/.claude/company-bin/cryptospace/core-just"
chk "core-just installed mode 555" sh -c "test -f '$H16' && test \"\$(stat -c %a '$H16' 2>/dev/null || stat -f %Lp '$H16')\" = 555"
chk "core-just placeholders filled" sh -c "! grep -q '@[A-Z_]*@' '$H16'"
chk "core-just compiles" python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$H16"
chk "core-just default network baked" grep -q '^NETWORK = "core_cardholder_network"$' "$H16"
chk "core-just default postgres baked" grep -q '^POSTGRES = "cardholder_local_postgres"$' "$H16"
chk "core-just docker bin baked" grep -q "^DOCKER = \"$T/bin14/docker\"\$" "$H16"
chk "cryptospace: excludedCommands exact core-just path and path *" jq -e --arg h "$H16" --arg hs "$H16 *" '.sandbox.excludedCommands|index($h) and index($hs)' "$CSS"
chk "cryptospace: no broad docker/just exclusion" sh -c "! jq -e '.sandbox.excludedCommands[]|select(test(\"^(docker|just)( |\$)\"))' '$CSS'"
chk "cryptospace: no unix socket allow" sh -c "! jq -e '.sandbox.network|has(\"allowUnixSockets\") or has(\"allowAllUnixSockets\")' '$CSS'"
chk "cryptospace: ask for core-just path and bare name" jq -e --arg h "Bash($H16*)" '.permissions.ask|index($h) and index("Bash(core-just*)")' "$CSS"
for r in 'Read(**/.envs/**)' 'Edit(**/.envs/**)' 'Read(//**/.envs/**)' 'Edit(//**/.envs/**)'; do
  chk "cryptospace: deny $r" jq -e --arg r "$r" '.permissions.deny|index($r)' "$CSS"
done
chk "cryptospace: Edit deny on company-bin" jq -e '.permissions.deny|index("Edit(~/.claude/company-bin/**)")' "$CSS"
chk "cryptospace: denyWrite on company-bin" jq -e '.sandbox.filesystem.denyWrite|index("~/.claude/company-bin")' "$CSS"
chk "round 16 narrowed: user settings untouched" test "$(cat "$HOME/.claude/settings.json")" = "$us16"
chk "round 16 narrowed: acme settings untouched" test "$(cat "$KS")" = "$ks16"
cj_added() { jq -r --argjson old "$cs16" '[(.permissions.deny // []) - ($old.permissions.deny // []), (.permissions.ask // []) - ($old.permissions.ask // []), (.sandbox.excludedCommands // []) - ($old.sandbox.excludedCommands // []), (.sandbox.filesystem.denyWrite // []) - ($old.sandbox.filesystem.denyWrite // [])] | flatten | .[]' "$CSS" | sort; }
cj_expect() { printf '%s\n' "Read(**/.envs/**)" "Edit(**/.envs/**)" "Read(//**/.envs/**)" "Edit(//**/.envs/**)" "Edit(~/.claude/company-bin/**)" "Bash($H16*)" "Bash(core-just*)" "$H16" "$H16 *" "~/.claude/company-bin"; }
chk "round 16 narrowed: cryptospace gains only core-just rules" sh -c 'test -z "$(comm -23 "$1" "$2")"' _ <(cj_added) <(cj_expect | sort)
for k in .permissions.allow .sandbox.filesystem.allowWrite .sandbox.network .env .hooks; do
  chk "round 16 narrowed: cryptospace $k unchanged" test "$(cfg "$CSS" "$k")" = "$(jq -c "$k" <<<"$cs16")"
done
chk "round 16 narrowed: no round 13 golangci cache" sh -c "! grep -rq golangci '$CSS' '$HOME/.claude/company-launch.zsh'"
chk "round 16 launcher puts company-bin on PATH" grep -q 'company-bin/$co' "$HOME/.claude/company-launch.zsh"
chk "round 16 report names the helper" grep -q 'cryptospace core-just' <<<"$o16"
o16b="$(APPLY=1 python3 "$S" "${O16[@]}" 2>&1)"
chk "round 16 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$o16b"
o16s="$(python3 "$S" --company acme --cryptospace-core-just --helper-python "$(command -v python3)" --docker-bin "$T/bin14/docker" --git-bin "$(command -v git)" "${NARROW[@]}" 2>&1)"
chk "round 16 --company acme skips install" grep -q 'cryptospace not selected' <<<"$o16s"
o16n="$(python3 "$S" "${O16[@]}" --core-network 'bad;name' 2>&1)" && rc16n=0 || rc16n=$?
if [ "$rc16n" != 0 ] && grep -q 'docker object name' <<<"$o16n"; then ok "round 16 rejects a bad --core-network"; else bad "round 16 rejects a bad --core-network"; fi
APPLY=1 python3 "$S" rollback "$ts16" >/dev/null 2>&1
chk "round 16 rollback restores settings" test "$(snap)" = "$before16"
chk "round 16 rollback removes helper" test ! -e "$H16"
o16c="$(APPLY=1 python3 "$S" "${O16[@]}" --core-network other_net --core-postgres other_pg 2>&1)"
ts16c="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$o16c")"
chk "round 16 custom network baked" grep -q '^NETWORK = "other_net"$' "$H16"
chk "round 16 custom postgres baked" grep -q '^POSTGRES = "other_pg"$' "$H16"
APPLY=1 python3 "$S" rollback "$ts16c" >/dev/null 2>&1
chk "round 16 second rollback restores settings" test "$(snap)" = "$before16"

echo "[round 18 ops exec (cryptospace only; cincel unchanged)]"
CN="$P/cincel"; mkdir -p "$CN/.claude" "$CN/repos/api/wt" "$CS/repos/backend/core/wt"
jq -n '{sandbox:{network:{allowedDomains:["gitlab.com"]}},permissions:{deny:["Bash(kubectl *)","Bash(aws *)"]}}' > "$CN/.claude/settings.json"
jq '.permissions.deny = ((.permissions.deny // []) + ["Bash(kubectl *)","Bash(aws *)","Read(~/.company-env/cryptospace/kubeconfig)"])' "$CS/.claude/settings.json" > "$T/cs18" && cat "$T/cs18" > "$CS/.claude/settings.json"
jq --arg P "$P" '.companies.cincel={roots:[$P+"/cincel"],settings:($P+"/cincel/.claude/settings.json")}' "$MAP" > "$T/map18" && mv "$T/map18" "$MAP"
EC="$HOME/.company-env/cryptospace"; mkdir -p "$EC" "$HOME/.company-env/cincel"
for n in kubeconfig kubeconfig-readonly; do printf 'x\n' > "$EC/$n"; done
jq -n '{cryptospace:{kube:{kubeconfig:"kubeconfig-readonly",context:"cryptospace-readonly",api_hosts:["k8s.cs.example"]}},cincel:{}}' > "$T/ops15.json"
jq '.cryptospace.exec={kubeconfig:"kubeconfig-exec",context:"cryptospace-exec",namespace:"cryptospace"}' "$T/ops15.json" > "$T/ops18.json"
O18B=(--company cryptospace --company cincel --kubectl-bin /usr/bin/true --direnv-bin "" --helper-python "$(command -v python3)" "${NARROW[@]}")
OB="$HOME/.claude/company-bin"; W="$OB/cryptospace/ops/kubectl-exec"
CSO="$CS/.claude/ops-settings.json"; CNO="$CN/.claude/ops-settings.json"; CNS="$CN/.claude/settings.json"
r18files() { for f in "$CNO" "$CNS" "$OB/cincel/ops-claude" "$OB/cincel/ops/ops.md" "$OB/cryptospace/ops-claude" "$OB/cryptospace/ops/kubectl-ro"; do printf '%s ' "$f"; cksum < "$f"; done; ls "$OB/cincel/ops"; }
# A: the round 15 config (no exec) with this code
before18="$(snap)"
oA="$(APPLY=1 python3 "$S" "${O18B[@]}" --ops-role --ops-config "$T/ops15.json" 2>&1)"; tsA="$(sed -n 's/.*rollback \([0-9T-]*\).*/\1/p' <<<"$oA" | head -1)"
chk "round 18 A (no exec block): applied" test -n "$tsA"
r18files > "$T/r18-A"; cp "$CSO" "$T/cso-A.json"; cp "$CSS" "$T/css-A.json"
chk "round 18 A: no kubectl-exec, no exec.json, no --exec-config" sh -c "test ! -e '$W' && test ! -e '$OB/cryptospace/ops/exec.json' && ! grep -q exec-config '$CSO'"
chk "round 18 A: cryptospace ops.md is the round 15 text (exec in Never, no exec section)" sh -c "grep -q '^  rollout, exec, port-forward, run; no AWS' '$OB/cryptospace/ops/ops.md' && ! grep -q 'kubectl-exec\|@EXEC' '$OB/cryptospace/ops/ops.md'"
APPLY=1 python3 "$S" rollback "$tsA" >/dev/null 2>&1
chk "round 18 A rollback restores settings" test "$(snap)" = "$before18"
# B: with the exec block
o18d="$(python3 "$S" "${O18B[@]}" --ops-role --ops-config "$T/ops18.json" 2>&1)"
chk "round 18 dry run writes nothing" test "$(snap)" = "$before18"
chk "round 18 dry run: exec ask reported, fails closed without the exec kubeconfig" grep -q 'cryptospace: .*exec ask via ~/.claude/company-bin/cryptospace/ops/kubectl-exec into cryptospace (~/.company-env/cryptospace/kubeconfig-exec missing: fails closed)' <<<"$o18d"
chk "round 18 dry run: warns the exec ServiceAccount needs Enrique's yes" grep -q "kubectl-exec fails closed until the exec ServiceAccount exists.*needs Enrique's yes" <<<"$o18d"
chk "round 18 dry run: cincel reported without exec" bash -c 'l="$(grep "^  cincel: " <<<"$1")"; test -n "$l" && ! grep -q exec <<<"$l"' _ "$o18d"
o18="$(APPLY=1 python3 "$S" "${O18B[@]}" --ops-role --ops-config "$T/ops18.json" 2>&1)"; ts18="$(sed -n 's/.*rollback \([0-9T-]*\).*/\1/p' <<<"$o18" | head -1)"
chk "round 18 apply: rollback ts" test -n "$ts18"
chk "kubectl-exec 555, exec.json 444" sh -c "test \"\$(stat -c %a '$W')\" = 555 && test \"\$(stat -c %a '$OB/cryptospace/ops/exec.json')\" = 444"
chk "kubectl-exec pinned: exec kubeconfig, context, namespace, kubectl bin; no placeholder" sh -c "grep -qx 'KCFG=\"$EC/kubeconfig-exec\"' '$W' && grep -qx 'KCTX=\"cryptospace-exec\"' '$W' && grep -qx 'NS=\"cryptospace\"' '$W' && grep -qx 'REAL=\"/usr/bin/true\"' '$W' && ! grep -q '__[A-Z]*__' '$W' && bash -n '$W'"
chk "exec.json names company, namespace, wrapper" jq -e --arg w "$W" '.=={company:"cryptospace",namespace:"cryptospace",wrapper:$w}' "$OB/cryptospace/ops/exec.json"
chk "cryptospace ops: ask rule for the wrapper's exact path" jq -e --arg r "Bash($W*)" '.permissions.ask|index($r)' "$CSO"
chk "cryptospace ops: excludedCommands exact path and path *" jq -e --arg w "$W" --arg ws "$W *" '.sandbox.excludedCommands|index($w) and index($ws)' "$CSO"
chk "cryptospace ops: no allow mentions exec" jq -e '[.permissions.allow[]|select(test("exec"))]|length==0' "$CSO"
chk "cryptospace ops: allow list unchanged from round 15" test "$(cfg "$CSO" .permissions.allow)" = "$(cfg "$T/cso-A.json" .permissions.allow)"
for r in 'Bash(kubectl exec*)' 'Bash(kubectl * exec *)' 'Bash(kubectl delete*)' 'Bash(kubectl apply*)' 'Bash(kubectl patch*)' 'Bash(kubectl edit*)' 'Bash(kubectl scale*)' 'Bash(kubectl rollout*)' 'Bash(kubectl cp*)' 'Bash(kubectl port-forward*)' 'Bash(kubectl debug*)' 'Bash(kubectl attach*)' 'Bash(kubectl run*)' 'Bash(kubectl create*)' 'Bash(kubectl label*)' 'Bash(kubectl annotate*)' 'Bash(kubectl * --kubeconfig*)' 'Bash(kubectl * --context*)' 'Bash(gh pr merge*)' 'Bash(glab mr merge*)' 'Bash(aws *)' 'Read(~/.company-env/cryptospace/kubeconfig-exec)' 'Edit(~/.company-env/cryptospace/kubeconfig-exec)' 'Edit(~/.claude/ops-audit/**)'; do
  chk "cryptospace ops still denies $r" jq -e --arg r "$r" '.permissions.deny|index($r)' "$CSO"
done
chk "cryptospace ops: the wall's wrapper denies are lifted (deny would beat the ask)" jq -e --arg r "Bash($W*)" '(.permissions.deny|index($r)|not) and (.permissions.deny|index("Bash(kubectl-exec*)")|not)' "$CSO"
chk "cryptospace ops: deny list = round 15 deny + exec kubeconfig and audit denies only" sh -c 'test "$(jq -c --slurpfile a "$1" "[.permissions.deny[]] - \$a[0].permissions.deny" "$2")" = "[\"Read(~/.company-env/cryptospace/kubeconfig-exec)\",\"Edit(~/.company-env/cryptospace/kubeconfig-exec)\",\"Edit(~/.company-env/cryptospace/kubeconfig-exec.expires)\",\"Edit(~/.claude/ops-audit/**)\"]"' _ "$T/cso-A.json" "$CSO"
chk "cryptospace ops: exec kubeconfig stays closed in the sandbox (not re-opened)" jq -e '(.sandbox.filesystem.denyRead|index("~/.company-env/cryptospace")) and ([.sandbox.filesystem.allowRead[]|select(test("kubeconfig-exec"))]|length==0)' "$CSO"
chk "cryptospace ops: hook gets --exec-config" jq -e --arg e "--exec-config \"$OB/cryptospace/ops/exec.json\"" '[.hooks.PreToolUse[].hooks[].command|select(endswith($e))]|length==1' "$CSO"
chk "cryptospace wall: Bash denies for the wrapper (path and bare name)" jq -e --arg r "Bash($W*)" '.permissions.deny|index($r) and index("Bash(kubectl-exec*)")' "$CSS"
chk "cryptospace wall: exec kubeconfig Read/Edit denied and denyRead" jq -e '(.permissions.deny|index("Read(~/.company-env/cryptospace/kubeconfig-exec)") and index("Edit(~/.company-env/cryptospace/kubeconfig-exec)")) and (.sandbox.filesystem.denyRead|index("~/.company-env/cryptospace/kubeconfig-exec"))' "$CSS"
chk "cryptospace wall: no ask or excludedCommands for the wrapper" bash -c "! grep -q 'kubectl-exec' <<<\"\$(jq -c '[.permissions.ask, .sandbox.excludedCommands]' '$CSS')\""
chk "cryptospace wall: gains only the round 18 rules" sh -c 'test "$(jq -c --slurpfile a "$1" "[([.permissions.deny[]] - \$a[0].permissions.deny), ([.sandbox.filesystem.denyRead[]?] - [\$a[0].sandbox.filesystem.denyRead[]?])]" "$2")" = "[[\"Bash($3*)\",\"Bash(kubectl-exec*)\",\"Read(~/.company-env/cryptospace/kubeconfig-exec)\",\"Edit(~/.company-env/cryptospace/kubeconfig-exec)\",\"Edit(~/.company-env/cryptospace/kubeconfig-exec.expires)\"],[\"~/.company-env/cryptospace/kubeconfig-exec\"]]"' _ "$T/css-A.json" "$CSS" "$W"
chk "cryptospace ops.md: exec section with the wrapper path, Never line updated" sh -c "grep -q '^## kubectl exec (cryptospace only, Enrique approves each exact command)' '$OB/cryptospace/ops/ops.md' && grep -qF '$W -n cryptospace [-c CONTAINER] [-i] deploy/NAME -- COMMAND' '$OB/cryptospace/ops/ops.md' && grep -q 'no exec except the approved kubectl-exec below' '$OB/cryptospace/ops/ops.md' && ! grep -q '@EXEC' '$OB/cryptospace/ops/ops.md'"
r18files > "$T/r18-B"
chk "cincel unchanged: ops settings, company settings, ops-claude, ops.md and file list identical to the no-exec run" bash -c "diff <(grep -v cryptospace '$T/r18-A') <(grep -v cryptospace '$T/r18-B')"
chk "cryptospace ops-claude and kubectl-ro identical to the no-exec run" bash -c "diff <(grep 'cryptospace/ops-claude \|kubectl-ro ' '$T/r18-A') <(grep 'cryptospace/ops-claude \|kubectl-ro ' '$T/r18-B')"
chk "cincel: no kubectl-exec, no exec.json, no --exec-config" sh -c "test ! -e '$OB/cincel/ops/kubectl-exec' && test ! -e '$OB/cincel/ops/exec.json' && ! grep -q 'exec-config\|kubectl-exec' '$CNO' '$CNS'"
chk "cincel ops.md: round 15 Never line, no exec section" sh -c "grep -q '^  rollout, exec, port-forward, run; no AWS' '$OB/cincel/ops/ops.md' && ! grep -q 'kubectl-exec\|@EXEC' '$OB/cincel/ops/ops.md'"
hookrun() {  # hookrun <ops-settings> <command>: run the installed ops-guard exactly as the hook command says
  local hc; hc="$(jq -r '.hooks.PreToolUse[].hooks[].command|select(test("ops-guard.py"))' "$1")"
  jq -n --arg c "$2" '{tool_name:"Bash",tool_input:{command:$c}}' | eval "$hc"
}
okc="$W -n cryptospace -c base-chart -i deploy/core-api -- python manage.py shell <<'PY'"$'\nprint(1)\nPY'
chk "installed cryptospace guard: valid exec is an ask" sh -c "$(declare -f hookrun); hookrun '$CSO' \"\$1\" | jq -e '.hookSpecificOutput.permissionDecision==\"ask\"'" _ "$okc"
chk "installed cryptospace guard: raw kubectl exec refused" sh -c "$(declare -f hookrun); hookrun '$CSO' 'kubectl -n cryptospace exec deploy/core-api -- id' | jq -e '.hookSpecificOutput.permissionDecision==\"deny\"'"
chk "installed cryptospace guard: exec into another namespace refused" sh -c "$(declare -f hookrun); hookrun '$CSO' '$W -n cryptospace-staging deploy/core-api -- id' | jq -e '.hookSpecificOutput.permissionDecision==\"deny\"'"
chk "installed cincel guard: the same exec refused" sh -c "$(declare -f hookrun); hookrun '$CNO' \"\$1\" | jq -e '.hookSpecificOutput.permissionDecision==\"deny\"'" _ "$okc"
chk "installed wrapper fails closed without the exec kubeconfig" sh -c "! '$W' -n cryptospace deploy/core-api -- id 2>'$T/w18' && grep -q 'exec is off: no exec kubeconfig' '$T/w18'"
o18b="$(APPLY=1 python3 "$S" "${O18B[@]}" --ops-role --ops-config "$T/ops18.json" 2>&1)"
chk "round 18 second apply: 0 changes" grep -q 'applied (0 change(s))' <<<"$o18b"
printf 'x\n' > "$EC/kubeconfig-exec"
o18p="$(python3 "$S" "${O18B[@]}" --ops-role --ops-config "$T/ops18.json" 2>&1)"
chk "round 18 with the exec kubeconfig present: reported present, no warning" bash -c "grep -q 'kubeconfig-exec present)' <<<\"\$1\" && ! grep -q 'kubectl-exec fails closed' <<<\"\$1\"" _ "$o18p"
rm -f "$EC/kubeconfig-exec"
APPLY=1 python3 "$S" rollback "$ts18" >/dev/null 2>&1
chk "round 18 rollback restores settings" test "$(snap)" = "$before18"
chk "round 18 rollback removes kubectl-exec, exec.json and ops-claude" sh -c "test ! -e '$W' && test ! -e '$OB/cryptospace/ops/exec.json' && test ! -e '$OB/cryptospace/ops-claude'"
r18bad() { jq "$1" "$T/ops18.json" > "$T/ops18bad.json"; ! python3 "$S" "${O18B[@]}" --ops-role --ops-config "$T/ops18bad.json" >/dev/null 2>&1; }
chk "round 18 refuses exec for cincel" r18bad '.cincel.exec={kubeconfig:"kubeconfig-exec",context:"cincel-exec",namespace:"cincel"}'
chk "round 18 refuses the read-only kubeconfig as exec kubeconfig" r18bad '.cryptospace.exec.kubeconfig="kubeconfig-readonly"'
chk "round 18 refuses the full company kubeconfig as exec kubeconfig" r18bad '.cryptospace.exec.kubeconfig="kubeconfig"'
chk "round 18 refuses an exec kubeconfig path" r18bad '.cryptospace.exec.kubeconfig="../kubeconfig-exec"'
chk "round 18 refuses another namespace" r18bad '.cryptospace.exec.namespace="cryptospace-staging"'
chk "round 18 refuses the default namespace" r18bad '.cryptospace.exec.namespace="default"'
chk "round 18 refuses the read-only context" r18bad '.cryptospace.exec.context="cryptospace-readonly"'
chk "round 18 refuses a missing context" r18bad 'del(.cryptospace.exec.context)'
chk "round 18 refuses extra exec keys" r18bad '.cryptospace.exec.token="t"'
chk "repo ops-config: cincel stays {} and only cryptospace has exec" jq -e '.cincel=={} and ([to_entries[]|select(.value|type=="object" and has("exec"))|.key]==["cryptospace"]) and .cryptospace.exec.namespace=="cryptospace"' "$R/ops/ops-config.json"
chk "repo ops-config validates (dry run)" python3 "$S" "${O18B[@]}" --ops-role --ops-config "$R/ops/ops-config.json"
chk "round 18 leaves the snapshot as before" test "$(snap)" = "$before18"

echo "[bb-pipelines (fake curl)]"
BBS="$T/company-bin/hooli/bb-pipelines"; chmod 755 "$BBS"; FC="$T/fakecurl"; mkdir -p "$FC"
cat > "$FC/curl" <<'X'
#!/bin/bash
printf '%s\n' "$@" > "$FAKE_ARGS"
for a in "$@"; do case "$a" in /dev/fd/*) cat "$a" > "$FAKE_CFG";; esac; done
url="${*: -1}"
case "$url" in
  *"/pipelines/?sort"*) echo '{"values":[{"build_number":42,"uuid":"{aa-1}","state":{"name":"COMPLETED","result":{"name":"FAILED"}},"target":{"ref_name":"main"},"created_on":"2026-11-23T10:00:00.000Z","duration_in_seconds":61}]}';;
  *"/steps/?"*) echo '{"values":[{"name":"build","uuid":"{5e-1}","state":{"name":"COMPLETED","result":{"name":"SUCCESSFUL"}}},{"name":"test","uuid":"{5e-2}","state":{"name":"COMPLETED","result":{"name":"FAILED"}}}]}';;
  *"/log") echo "LOG $url";;
esac
X
chmod 755 "$FC/curl"
bb() { PATH="$FC:$PATH" FAKE_ARGS="$T/bbargs" FAKE_CFG="$T/bbcfg" BITBUCKET_TOKEN=tok-SECRET BITBUCKET_EMAIL=me@example.com "$BBS" "$@"; }
chk "bb-pipelines: shellcheck" shellcheck "$BBS"
chk "bb-pipelines: lists builds" sh -c "$(declare -f bb); FC='$FC' T='$T' BBS='$BBS'; bb payments 5 | grep -q '^#42	COMPLETED	FAILED	main'"
chk "bb-pipelines: GET to acme-ws, n in the URL" sh -c "grep -qx GET '$T/bbargs' && tail -1 '$T/bbargs' | grep -qx 'https://api.bitbucket.org/2.0/repositories/acme-ws/payments/pipelines/?sort=-created_on&pagelen=5'"
chk "bb-pipelines: token not on the command line, only in the fd config" sh -c "! grep -q SECRET '$T/bbargs' && grep -q 'user = \"me@example.com:tok-SECRET\"' '$T/bbcfg'"
chk "bb-pipelines: log picks the failed step" sh -c "$(declare -f bb); FC='$FC' T='$T' BBS='$BBS'; bb payments log 42 | grep -q 'steps/%7B5e-2%7D/log$'"
for bad in "payments -X" "payments --request POST" "x/y" "payments 0" "payments 101" "payments delete 4" "payments log 42 x"; do
  # shellcheck disable=SC2086
  chk "bb-pipelines refuses: $bad" sh -c "$(declare -f bb); FC='$FC' T='$T' BBS='$BBS'; ! bb $bad"
done
chk "bb-pipelines: missing email explains the file" sh -c "BITBUCKET_TOKEN=x '$BBS' r 2>&1 | grep -q 'bitbucket-user'"


echo "[bb-pipelines without a workspace]"
chk "generic bb-pipelines asks for a workspace" sh -c "BITBUCKET_TOKEN=x BITBUCKET_EMAIL=y '$R/lib/bb-pipelines' r 2>&1 | grep -q 'no workspace'"

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
