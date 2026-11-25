#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2015  # literal $ in jq programs; A && B || C on purpose
# Offline tests of the read-only orca-status helper (lib/orca-status.in) and its install through
# scripts/session-fixes.py --orca-status (round 19). Fake Orca CLI, fake ps and fake
# ~/.claude/sessions in a throwaway HOME. Touches nothing outside a temp folder.
#   tests/test-orca-status.sh
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"; S="$R/scripts/session-fixes.py"; IN="$R/lib/orca-status.in"
FX="$R/tests/fixtures/session-fixes"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT; [ -n "${KEEP:-}" ] && trap - EXIT && echo "kept $T"
pass=0; fail=0
ok()  { printf '  PASS  %s\n' "$*"; pass=$((pass+1)); }
bad() { printf '  FAIL  %s\n' "$*"; fail=$((fail+1)); }
chk() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }

mkdir -p "$T/real"; ln -s "$T/real" "$T/home"
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
unset CLAUDECODE CLAUDE_COMPANY || true
HR="$(cd "$HOME" && pwd -P)"
P="$HR/Documents/projects.nosync"; K="$P/acme"; C="$K/globex"; U="$P/umbrella"; W="$HR/orca/workspaces"
mkdir -p "$HR/.claude/sessions" "$W"
printf '[user]\n\tname = t\n\temail = t@example.com\n' > "$HOME/.gitconfig"
mkrepo() { mkdir -p "$1" && git -C "$1" init -q -b main && git -C "$1" commit -q --allow-empty -m init; }
for d in "$K" "$C" "$U"; do mkdir -p "$d/.claude"; echo '{}' > "$d/.claude/settings.json"; done
mkrepo "$K/shop/repos/web"; mkrepo "$C/repos/core"; mkrepo "$U/repos/app"; mkrepo "$K/easy-meat/repos/api"
git -C "$K/shop/repos/web" worktree add -q "$K/shop/worktrees/live1" -b live1
git -C "$K/shop/repos/web" worktree add -q "$K/shop/worktrees/busy1" -b busy1
git -C "$K/shop/repos/web" worktree add -q "$K/shop/worktrees/orph1" -b orph1
git -C "$K/shop/repos/web" worktree add -q "$K/shop/worktrees/dup1" -b dup1
git -C "$K/shop/repos/web" worktree add -q "$K/shop/worktrees/nocl" -b nocl
git -C "$K/shop/repos/web" worktree add -q "$K/shop/worktrees/brmis" -b brmis
git -C "$K/shop/repos/web" worktree add -q "$K/shop/worktrees/wait1" -b wait1
git -C "$K/shop/repos/web" worktree add -q "$K/shop/worktrees/notab" -b notab
git -C "$K/shop/repos/web" worktree add -q "$W/web/outside1" -b outside1     # Orca default folder, outside roots
git -C "$K/easy-meat/repos/api" worktree add -q "$K/easy-meat/worktrees/em1" -b em1
git -C "$C/repos/core" worktree add -q "$C/worktrees/g1" -b g1
git -C "$U/repos/app" worktree add -q "$U/worktrees/u1" -b u1
MAP="$HR/.claude/company-map.json"
jq -n --arg P "$P" '{companies:{
  acme:{roots:[$P+"/acme"],settings:($P+"/acme/.claude/settings.json")},
  globex:{roots:[$P+"/acme/globex"],settings:($P+"/acme/globex/.claude/settings.json")},
  umbrella:{roots:[$P+"/umbrella"],settings:($P+"/umbrella/.claude/settings.json")}}}' > "$MAP"
echo '{"permissions":{"deny":[]}}' > "$HR/.claude/settings.json"
cp "$FX/company-launch.zsh" "$HR/.claude/company-launch.zsh"

# ---- fake Orca ----
FO="$T/fakeorca"; mkdir -p "$FO" "$T/orcadir"
RT="$T/orcadir/orca-runtime.json"; printf '{"pid":1,"authToken":"TOKEN-SECRET-123"}\n' > "$RT"
cat > "$FO/orca" <<X
#!/bin/bash
printf '%s\n' "\$*" >> "$FO/calls"; env | sort > "$FO/env"
mode="\$(cat "$FO/mode" 2>/dev/null)"
if [ "\$mode" = fail ]; then echo '{"ok":false,"error":{"code":"x","message":"auth failed for token TOKEN-SECRET-123"}}'; exit 1; fi
if [ "\$mode" = garbage ]; then echo 'panic: token TOKEN-SECRET-123'; exit 1; fi
case "\$1 \$2" in
  "terminal list") cat "$FO/terms.json";;
  "agent list") cat "$FO/agents.json";;
  "worktree list") cat "$FO/wts.json";;
  *) echo '{"ok":false,"error":{"message":"unexpected"}}'; exit 1;;
esac
X
chmod 755 "$FO/orca"
SH="$K/shop/worktrees"
term() {  # handle path branch tab leaf orphaned connected lastOutputAt
  printf '{"handle":"%s","worktreePath":"%s","branch":"refs/heads/%s","tabId":"%s","leafId":"%s","orphaned":%s,"connected":%s,"lastOutputAt":%s,"title":"secret title TOKEN-SECRET-123","preview":"export API_KEY=PREVIEW-SECRET-999","worktreeId":"r1::%s"}' "$@" "$2"
}
{
  echo '{"ok":true,"result":{"terminals":['
  term term_live "$SH/live1" live1 t1 l1 false true 100; echo ,
  term term_busy "$SH/busy1" busy1 t2 l2 false true 100; echo ,
  term term_orph "$SH/orph1" orph1 t3 l3 true true 100; echo ,
  term term_disc "$SH/orph1" orph1 t4 l4 false false 100; echo ,
  term term_dupold "$SH/dup1" dup1 t5 l5 false true 100; echo ,
  term term_dupnew "$SH/dup1" dup1 t6 l6 false true 200; echo ,
  term term_shell "$SH/nocl" nocl t7 l7 false true 100; echo ,
  term term_brmis "$SH/brmis" otherbranch t8 l8 false true 100; echo ,
  term term_gone "$SH/deleted" deleted t9 l9 false true 100; echo ,
  term term_wait "$SH/wait1" wait1 t10 l10 false true 100; echo ,
  term term_out "$W/web/outside1" outside1 t11 l11 false true 100; echo ,
  term term_em "$K/easy-meat/worktrees/em1" em1 t12 l12 false true 100; echo ,
  term term_globex "$C/worktrees/g1" g1 t13 l13 false true 100; echo ,
  term term_umb "$U/worktrees/u1" u1 t14 l14 false true 100; echo ,
  echo '{"handle":"term_float","worktreePath":"","worktreeId":"global-floating-terminal","orphaned":false,"connected":true}'
  echo ']}}'
} > "$FO/terms.json"
ag() { printf '{"paneKey":"%s","agent":"claude","state":"%s","worktreeId":"r1::%s","title":"TOKEN-SECRET-123","lastAssistantMessage":"PREVIEW-SECRET-999","orcaSessionId":"SESSION-ID-777"}' "$@"; }
{
  echo '{"ok":true,"result":{"agents":['
  ag t1:l1 "done" "$SH/live1"; echo ,; ag t2:l2 "working" "$SH/busy1"; echo ,; ag t3:l3 "done" "$SH/orph1"; echo ,
  ag t5:l5 "idle" "$SH/dup1"; echo ,; ag t6:l6 "done" "$SH/dup1"; echo ,; ag t8:l8 "done" "$SH/brmis"; echo ,
  ag t10:l10 "waiting" "$SH/wait1"; echo ,; ag t11:l11 "done" "$W/web/outside1"; echo ,; ag t12:l12 "done" "$K/easy-meat/worktrees/em1"; echo ,
  ag t13:l13 "done" "$C/worktrees/g1"; echo ,; ag t14:l14 "done" "$U/worktrees/u1"
  echo ']}}'
} > "$FO/agents.json"
{
  echo '{"ok":true,"result":{"worktrees":['
  sep=""
  for p in "$K/shop/repos/web:main" "$SH/live1:live1" "$SH/busy1:busy1" "$SH/orph1:orph1" "$SH/dup1:dup1" "$SH/nocl:nocl" \
           "$SH/brmis:brmis" "$SH/wait1:wait1" "$SH/notab:notab" "$W/web/outside1:outside1" "$K/easy-meat/worktrees/em1:em1" \
           "$C/worktrees/g1:g1" "$U/worktrees/u1:u1"; do
    printf '%s{"path":"%s","branch":"refs/heads/%s","repoId":"r1"}\n' "$sep" "${p%:*}" "${p##*:}"; sep=,
  done
  echo ']}}'
} > "$FO/wts.json"
# ~/.claude/sessions: live Claude processes (pid -> cwd); fake ps knows which pids are alive
n=1000
for d in live1 busy1 orph1 dup1 dup1 brmis wait1; do n=$((n+1)); printf '{"sessionId":"SESSION-ID-777","cwd":"%s","status":"idle"}' "$SH/$d" > "$HR/.claude/sessions/$n.json"; done
printf '{"sessionId":"x","cwd":"%s"}' "$W/web/outside1" > "$HR/.claude/sessions/2001.json"
printf '{"sessionId":"x","cwd":"%s"}' "$K/easy-meat/worktrees/em1" > "$HR/.claude/sessions/2002.json"
printf '{"sessionId":"x","cwd":"%s"}' "$SH/nocl" > "$HR/.claude/sessions/2003.json"   # dead pid
printf 'not json' > "$HR/.claude/sessions/2004.json"
FP="$T/fakeps"; mkdir -p "$FP"
cat > "$FP/ps" <<X
#!/bin/bash
printf '%s\n' "\$*" >> "$FP/calls"
[ -e "$FP/fail" ] && { echo "ps: operation not permitted" >&2; exit 1; }
for p in 1001 1002 1003 1004 1005 1006 2001 2002; do echo "\$p /Users/x/.local/bin/claude"; done
echo "1007 node"
echo "2003 /bin/zsh"
X
chmod 755 "$FP/ps"

H="$T/orca-status-acme"
sed -e "s|@PYTHON@|$(command -v python3)|" -e "s|@COMPANY@|acme|" -e "s|@MAP@|$MAP|" -e "s|@ORCA_CLI@|$FO/orca|" \
    -e "s|@ORCA_FILE@|$RT|" -e "s|@SELF@|$H|" -e "s|@PS@|$FP/ps|" "$IN" > "$H"; chmod 555 "$H"
chk "template: all placeholders filled" sh -c "! grep -q '@[A-Z_]*@' '$H'"
snapf() { find "$T/real" "$FO" -path "$FO/calls" -prune -o -path "$FO/env" -prune -o -type f -print0 | sort -z | xargs -0 cksum | cksum; }

echo "[read-only status, human output]"
before="$(snapf)"
out="$(SECRET_TOKEN_ENV=ENV-SECRET-555 "$H" 2>&1)"; rc=$?
chk "runs (rc 0)" test "$rc" = 0
chk "live tab: marked live"                   sh -c "grep -F 'term_live' <<'Y' | grep -q '^  live '
$out
Y"
st() { awk -v h="$1" '$1!="->" && $2==h{print $1}' <<<"$out"; }
chk "live1: status live"                      test "$(st term_live)" = live
chk "busy1: status busy"                      test "$(st term_busy)" = busy
chk "orph1: orphaned"                         test "$(st term_orph)" = orphaned
chk "orph1: disconnected"                     test "$(st term_disc)" = disconnected
chk "nocl: shell tab without Claude"          test "$(st term_shell)" = no-claude
chk "brmis: branch mismatch"                  test "$(st term_brmis)" = mismatch
chk "deleted worktree: mismatch"              test "$(st term_gone)" = mismatch
chk "deleted worktree: reasons say not in Orca and missing on disk" sh -c "line(){ grep -F -- \"\$1\"; }; grep term_gone <<'Y' | grep -q 'not in Orca.*missing on disk'
$out
Y"
chk "wait1: live (waiting; npm install runs as node)" test "$(st term_wait)" = live
chk "live1 advice: reuse term_live"           sh -c "grep -q -- '-> reuse term_live ' <<'Y'
$out
Y"
chk "busy1 advice: mail it, no second session" sh -c "grep -q -- '-> term_busy .* is working: send orchestration mail' <<'Y'
$out
Y"
chk "orph1 advice: new tab with claude --continue in the same worktree" sh -c "grep -A3 '^~/Documents/projects.nosync/acme/shop/worktrees/orph1 ' <<'Y' | grep -q -- \"-> no live Claude tab: .*orca terminal create --worktree path:$SH/orph1 --title <role> --command 'claude --continue' --json\"
$out
Y"
chk "dup1 advice: reuse newest, leave the other" sh -c "grep -q -- '-> reuse term_dupnew .*1 other Claude tab(s) here: leave them, the nightly cleanup' <<'Y'
$out
Y"
chk "wait1 advice: unblock, no new tab"        sh -c "grep -q -- '-> reuse term_wait .*waits for an answer: unblock it' <<'Y'
$out
Y"
chk "brmis advice: no live tab -> continue command" sh -c "grep -A3 'worktrees/brmis ' <<'Y' | grep -q \"claude --continue\"
$out
Y"
chk "worktree outside roots, main checkout in acme: included" test "$(st term_out)" = live
chk "easy-meat sub-wall included in acme"     test "$(st term_em)" = live
chk "nested company globex left out"          sh -c "! grep -q term_globex <<'Y'
$out
Y"
chk "other company umbrella left out"         sh -c "! grep -q term_umb <<'Y'
$out
Y"
chk "global floating terminal left out"       sh -c "! grep -q term_float <<'Y'
$out
Y"
chk "worktree without tabs hidden by default" sh -c "! grep -q 'worktrees/notab' <<'Y'
$out
Y"
chk "says it is read only"                    sh -c "grep -q '^read only: nothing was closed, sent or changed' <<'Y'
$out
Y"
for s in TOKEN-SECRET-123 PREVIEW-SECRET-999 SESSION-ID-777 ENV-SECRET-555 'secret title'; do
  chk "never prints: $s" sh -c "! grep -qF '$s' <<'Y'
$out
Y"
done
chk "filesystem unchanged after a run"        test "$(snapf)" = "$before"
chk "only read-only Orca calls"               sh -c "! grep -vE '^(terminal list|agent list|worktree list --limit=500) --json$' '$FO/calls'"
chk "exactly the three list calls"            test "$(sort -u "$FO/calls" | wc -l | tr -d ' ')" = 3
chk "Orca gets a clean env (no caller secrets)" sh -c "! grep -q ENV-SECRET-555 '$FO/env' && ! grep -q '^SECRET_TOKEN_ENV' '$FO/env' && grep -q '^PATH=/usr/bin:/bin:/usr/sbin:/sbin$' '$FO/env'"
chk "ps called only with -o pid=,comm= -p"     sh -c "! grep -vE '^-o pid=,comm= -p [0-9,]+$' '$FP/calls'"
chk "helper source: Orca calls limited to list verbs" sh -c "grep -q 'READ_ONLY = {(\"terminal\", \"list\"), (\"agent\", \"list\"), (\"worktree\", \"list\")}' '$IN'"
chk "helper source: no close/send/kill/rm/create calls in code" sh -c "! grep -nE 'os\\.kill|\"close\"|\"send\"|\"rm\"|os\\.remove|os\\.unlink|shutil|open\\([^)]*, *[\"\\x27][wa]' '$IN'"
chk "helper source: never opens the Orca runtime file" sh -c "! grep -q 'open(ORCA_FILE' '$IN'"

echo "[filters and json]"
o2="$("$H" --worktree "$SH/dup1" 2>&1)"
chk "--worktree: only that worktree" sh -c "test \"\$(grep -c '^~' <<'Y'
$o2
Y
)\" = 1 && grep -q term_dupnew <<'Y2'
$o2
Y2"
o3="$("$H" --worktree "$SH/notab" 2>&1)"
chk "--worktree with no tab: continue command" sh -c "grep -q \"orca terminal create --worktree path:$SH/notab .*claude --continue\" <<'Y'
$o3
Y"
chk "--worktree outside the company refused" sh -c "! '$H' --worktree '$U/worktrees/u1' 2>/dev/null"
o4="$("$H" --under "$K/easy-meat" 2>&1)"
chk "--under easy-meat: only the sub-wall" sh -c "grep -q term_em <<'Y' && ! grep -q term_live <<'Y2'
$o4
Y
$o4
Y2"
chk "--under outside the company refused" sh -c "'$H' --under '$U' 2>&1 | grep -q 'not in acme'"
chk "--all lists worktrees without tabs" sh -c "'$H' --all | grep -A1 'worktrees/notab ' | grep -q '(no terminals)'"
j="$("$H" --json 2>&1)"
chk "--json parses and says read_only"   sh -c "jq -e '.read_only==true and .company==\"acme\"' >/dev/null <<'Y'
$j
Y"
chk "--json: live1 reuse term_live"       sh -c "jq -e '.worktrees[]|select(.worktree|endswith(\"/live1\"))|.action==\"reuse\" and .reuse==\"term_live\"' >/dev/null <<'Y'
$j
Y"
chk "--json: orph1 action new"            sh -c "jq -e '.worktrees[]|select(.worktree|endswith(\"/orph1\"))|.action==\"new\" and .reuse==null' >/dev/null <<'Y'
$j
Y"
chk "--json: no preview or session ids"   sh -c "! grep -qE 'PREVIEW-SECRET|SESSION-ID|TOKEN-SECRET|preview' <<'Y'
$j
Y"
for badarg in "--close" "--kill term_live" "list" "--worktree" "--under x --under y" "-x"; do
  # shellcheck disable=SC2086
  chk "refuses: $badarg" sh -c "'$H' $badarg >/dev/null 2>&1; test \$? = 2"
done

echo "[session checks]"
chk "wrong CLAUDE_COMPANY refused"         sh -c "CLAUDE_COMPANY=umbrella '$H' 2>&1 | grep -q \"this is acme's tool\""
chk "inside Claude without company refused" sh -c "CLAUDECODE=1 '$H' 2>&1 | grep -q 'CLAUDE_COMPANY must be acme'"
chk "inside acme's session accepted"       sh -c "CLAUDECODE=1 CLAUDE_COMPANY=acme '$H' >/dev/null"
chk "wall shell (no Claude env) accepted"   sh -c "env -u CLAUDECODE -u CLAUDE_COMPANY '$H' >/dev/null"
: > "$FO/calls"; chmod 000 "$RT"
if [ -r "$RT" ]; then ok "runtime unreadable (skipped: running as root)"; ok "no Orca call (skipped)"; else
chk "runtime file unreadable: stops with guidance" sh -c "'$H' 2>&1 | grep -q 'Orca runtime unavailable'; '$H' >/dev/null 2>&1; test \$? = 2"
chk "runtime file unreadable: no Orca call"       test ! -s "$FO/calls"
fi
chmod 600 "$RT"

echo "[failure modes]"
echo fail > "$FO/mode"
e="$("$H" 2>&1)"; rc=$?
chk "Orca error: rc 1, generic message"     sh -c "test $rc = 1 && grep -q 'details suppressed' <<'Y'
$e
Y"
chk "Orca error: token never echoed"        sh -c "! grep -q TOKEN-SECRET <<'Y'
$e
Y"
echo garbage > "$FO/mode"
chk "Orca non-JSON: token never echoed"     sh -c "! '$H' 2>&1 | grep -q TOKEN-SECRET"
rm -f "$FO/mode"; touch "$FP/fail"
o5="$("$H" 2>&1)"
chk "ps fails: tabs marked unknown"         test "$(awk '$1!="->" && $2=="term_live"{print $1}' <<<"$o5")" = unknown
chk "ps fails: advice is verify, never a new session" sh -c "grep -A3 'worktrees/live1 ' <<'Y' | grep -q 'uncertain: stop and report; do not open a duplicate'
$o5
Y"
rm -f "$FP/fail"; mv "$HR/.claude/sessions" "$HR/.claude/sessions.off"
chk "no sessions folder: unknown, not 'new'" sh -c "'$H' | grep -A3 'worktrees/live1 ' | grep -q 'uncertain'"
mv "$HR/.claude/sessions.off" "$HR/.claude/sessions"
cp "$FO/agents.json" "$T/agents.bak"; jq '.result.agents |= map(if .paneKey=="t1:l1" then .agent="codex" else . end)' "$T/agents.bak" > "$FO/agents.json"
chk "other agent kind on the pane: unknown" test "$("$H" | awk '$1!="->" && $2=="term_live"{print $1}')" = unknown
cp "$T/agents.bak" "$FO/agents.json"
chk "control characters in Orca data are neutralised" sh -c "jq '.result.terminals[0].handle=\"term_\u001b[31mX\"' '$FO/terms.json' > '$T/t2' && cp '$FO/terms.json' '$T/t1' && cp '$T/t2' '$FO/terms.json' && ! '$H' | grep -q \$'\\x1b'; r=\$?; cp '$T/t1' '$FO/terms.json'; exit \$r"

echo "[session-fixes --orca-status install (narrowed, round 19)]"
NO=(--no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate)
OS=(--orca-status --helper-python "$(command -v python3)" --orca-cli "$FO/orca" --orca-file "$RT" --ps-bin "$FP/ps")
sf() { python3 "$S" --map "$MAP" --user-settings "$HR/.claude/settings.json" --launcher "$HR/.claude/company-launch.zsh" "$@"; }
snaps() { find "$HR/.claude" "$P" -name '*.json' -o -name '*.zsh' -o -name orca-status 2>/dev/null | sort | xargs cksum 2>/dev/null | cksum; }
b0="$(snaps)"
d="$(sf "${NO[@]}" "${OS[@]}" 2>&1)"
chk "dry run writes nothing"                test "$(snaps)" = "$b0"
chk "dry run lists the helper per company"  test "$(grep -c '(read only: terminal/agent/worktree list' <<<"$d")" = 3
chk "--ps-bin must be absolute"             sh -c "! python3 '$S' --map '$MAP' --user-settings '$HR/.claude/settings.json' ${NO[*]} --orca-status --ps-bin ps"
chk "--helper-python must be absolute"      sh -c "! python3 '$S' --map '$MAP' --user-settings '$HR/.claude/settings.json' ${NO[*]} --orca-status --helper-python python3"
chk "without the flag: not installed"       sh -c "python3 '$S' --map '$MAP' --user-settings '$HR/.claude/settings.json' ${NO[*]} | grep -q 'not installed (no --orca-status)'"
a="$(APPLY=1 sf "${NO[@]}" "${OS[@]}" 2>&1)"
ts="$(sed -n 's/.*rollback \([0-9-]*\)$/\1/p' <<<"$a")"
chk "apply prints rollback ts"              test -n "$ts"
for co in acme globex umbrella; do
  f="$(jq -r ".companies.$co.settings" "$MAP")"; h="$HOME/.claude/company-bin/$co/orca-status"
  chk "$co: installed, mode 555"            test "$(stat -c %a "$h" 2>/dev/null || stat -f %Lp "$h")" = 555
  chk "$co: bakes company, python -I, ps"   sh -c "grep -q '^COMPANY = \"$co\"$' '$h' && head -1 '$h' | grep -q '^#!/.*python3 -I$' && grep -q '^PS = \"$FP/ps\"$' '$h'"
  chk "$co: excludedCommands = exact path" test "$(jq -c '.sandbox.excludedCommands' "$f")" = "[\"$h\",\"$h *\"]"
  chk "$co: ask rules path and bare name"   test "$(jq -c "[.permissions.ask[]|select(.==\"Bash($h*)\" or .==\"Bash(orca-status*)\")]|length" "$f")" = 2
  chk "$co: company-bin denyWrite + Edit deny" test "$(jq -c '[(.sandbox.filesystem.denyWrite[]|select(.=="~/.claude/company-bin")), (.permissions.deny[]|select(.=="Edit(~/.claude/company-bin/**)"))]|length' "$f")" = 2
  chk "$co: no allow rule, Orca folder not opened" test "$(jq -c '[(.permissions.allow[]?), (.sandbox.filesystem.allowRead[]?|select(test("orca")))]|length' "$f")" = 0
done
chk "installed acme helper works"           sh -c "'$HR/.claude/company-bin/acme/orca-status' | grep -q 'term_live'"
chk "installed globex helper sees only globex" bash -c "o=\$('$HR/.claude/company-bin/globex/orca-status'); grep -q term_globex <<<\"\$o\" && ! grep -q term_live <<<\"\$o\""
chk "launcher: company-bin first on PATH (one block)" test "$(grep -c 'company-bin/\$co' "$HR/.claude/company-launch.zsh")" = 1
r2="$(APPLY=1 sf "${NO[@]}" "${OS[@]}" 2>&1)"
chk "second apply: 0 changes (idempotent)"  grep -q 'applied (0 change(s)); nothing to roll back' <<<"$r2"
APPLY=1 python3 "$S" --manifest-dir "$HR/.claude/session-fixes" rollback "$ts" >/dev/null 2>&1
chk "rollback removes the helpers"          test -z "$(find "$HR/.claude/company-bin" -name orca-status 2>/dev/null)"
chk "rollback restores the settings"        test "$(snaps)" = "$b0"

echo "result: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
