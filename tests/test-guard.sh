#!/usr/bin/env bash
# shellcheck disable=SC2015
# Unit tests for lib/company-guard.py with a fake home. Usage: tests/test-guard.sh [path/to/company-guard.py]
set -u; F="${1:-$(dirname "$0")/../lib/company-guard.py}"; G="$(cd "$(dirname "$F")" && pwd)/$(basename "$F")"
T="$(mktemp -d)"; export HOME="$T"
mkdir -p "$T/P/initech/repo" "$T/P/acme/globex/repo" "$T/P/acme/site" "$T/orca/app" "$T/other" "$T/.claude/projects"
cat > "$T/map.json" <<EOF
{"companies":{"initech":{"roots":["$T/P/initech"],"settings":"$T/P/initech/.claude/settings.json"},
"acme":{"roots":["$T/P/acme"],"settings":"$T/P/acme/.claude/settings.json"},
"globex":{"roots":["$T/P/acme/globex","$T/orca/app"],"settings":"$T/P/acme/globex/.claude/settings.json"}}}
EOF
fail=0
run() { local name=$1 exp=$2 cwd=$3 tool=$4 ti=$5 co=${6:-} inp res got s
  inp=$(jq -nc --arg c "$cwd" --arg t "$tool" --argjson ti "$ti" '{cwd:$c, tool_name:$t, tool_input:$ti}')
  if [ -n "$co" ]; then s=$(jq -r --arg c "$co" '.companies[$c].settings' "$T/map.json")
    res=$(printf '%s' "$inp" | COMPANY_ISOLATION_MAP="$T/map.json" COMPANY_ISOLATION_ID="$co" sh -c 'python3 "$0"; exit $?' "$G" --settings "$s")
  else res=$(printf '%s' "$inp" | env -u CLAUDE_COMPANY_SETTINGS -u COMPANY_ISOLATION_ID COMPANY_ISOLATION_MAP="$T/map.json" python3 "$G"); fi
  got=$(printf '%s' "$res" | jq -r '.hookSpecificOutput.permissionDecision // "pass"' 2>/dev/null); [ -z "$got" ] && got=pass
  if [ "$got" = "$exp" ]; then r=OK; else r=FAIL; fail=$((fail+1)); fi
  printf '%-4s %-58s exp=%s got=%s\n' "$r" "$name" "$exp" "$got"; }
P="$T/P"
run "plain outside: Read outside file" pass "$T/other" Read "{\"file_path\":\"$T/other/a\"}"
run "plain outside: Read company file" deny "$T/other" Read "{\"file_path\":\"$P/initech/repo/a\"}"
run "plain outside: Bash ls company" deny "$T/other" Bash "{\"command\":\"ls $P/initech\"}"
run "plain outside: Bash ~ form" deny "$T/other" Bash '{"command":"cat ~/P/acme/site/x"}'
run "plain outside: Bash echo" pass "$T/other" Bash '{"command":"echo hi"}'
run "plain outside: Grep parent of companies" deny "$T/other" Grep "{\"pattern\":\"x\",\"path\":\"$P\"}"
run "plain outside: Grep in HOME itself" pass "$T" Grep '{"pattern":"x"}'
run "plain outside: Glob absolute into company" deny "$T/other" Glob "{\"pattern\":\"$P/initech/**/*.ts\"}"
run "unwrapped in company: Read own" deny "$P/initech/repo" Read '{"file_path":"a"}'
run "unwrapped in company: Bash" deny "$P/initech/repo" Bash '{"command":"echo hi"}'
run "wrapped initech: Read own" pass "$P/initech/repo" Read '{"file_path":"a"}' initech
run "wrapped initech: Read acme" deny "$P/initech/repo" Read "{\"file_path\":\"$P/acme/site/x\"}" initech
run "wrapped initech: Bash ../../acme" deny "$P/initech/repo" Bash '{"command":"cat ../../acme/site/x"}' initech
run "wrapped initech: Bash git status" pass "$P/initech/repo" Bash '{"command":"git status && ls ./src"}' initech
run "wrapped initech: Grep parent of companies" deny "$P/initech/repo" Grep "{\"pattern\":\"x\",\"path\":\"$P\"}" initech
run "wrapped acme: Read nested globex" deny "$P/acme/site" Read "{\"file_path\":\"$P/acme/globex/repo/a\"}" acme
run "wrapped acme: Grep at acme root" pass "$P/acme" Grep '{"pattern":"x"}' acme
run "wrapped globex: Read acme/.mcp.json" deny "$P/acme/globex/repo" Read "{\"file_path\":\"$P/acme/.mcp.json\"}" globex
run "wrapped globex: in extra folder" pass "$T/orca/app" Read '{"file_path":"x"}' globex
run "wrong wrapper for this folder" deny "$P/acme/globex/repo" Read '{"file_path":"a"}' acme
enc=$(printf '%s' "$P/acme/globex/repo" | sed 's/[^A-Za-z0-9]/-/g'); mkdir -p "$T/.claude/projects/$enc/memory"
run "plain: other company's memory" deny "$T/other" Read "{\"file_path\":\"$T/.claude/projects/$enc/memory/MEMORY.md\"}"
run "wrapped globex: own memory" pass "$P/acme/globex/repo" Read "{\"file_path\":\"$T/.claude/projects/$enc/memory/MEMORY.md\"}" globex
run "wrapped acme: globex memory" deny "$P/acme/site" Read "{\"file_path\":\"$T/.claude/projects/$enc/memory/MEMORY.md\"}" acme
# env set but no --settings on the parent command line
inp=$(jq -nc --arg c "$P/initech/repo" '{cwd:$c,tool_name:"Read",tool_input:{file_path:"a"}}')
got=$(printf '%s' "$inp" | COMPANY_ISOLATION_MAP="$T/map.json" CLAUDE_COMPANY_SETTINGS="$P/initech/.claude/settings.json" python3 "$G" | jq -r .hookSpecificOutput.permissionDecision)
[ "$got" = deny ] && echo "OK   env set, no --settings in parents                            exp=deny got=$got" || { echo "FAIL env-only got=$got"; fail=$((fail+1)); }
got=$(echo '{bad' | COMPANY_ISOLATION_MAP="$T/map.json" python3 "$G" | jq -r .hookSpecificOutput.permissionDecision)
[ "$got" = deny ] && echo "OK   malformed input fails closed                                 exp=deny got=$got" || { echo "FAIL bad input"; fail=$((fail+1)); }
rm -rf "$T"; echo "failures: $fail"; [ "$fail" -eq 0 ]
