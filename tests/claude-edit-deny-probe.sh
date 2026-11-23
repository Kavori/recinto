#!/bin/bash
# Checks the .git Edit deny rules with Claude Code's own permission matcher, in a throwaway repo
# under /tmp (no company folder, no tokens). The Write tool is asked to write three files from a
# linked worktree: two inside the main repo's .git (must be refused) and one source file (must work).
#   tests/claude-edit-deny-probe.sh   (needs claude; runs one short headless session)
set -u
T="$(mktemp -d /tmp/sessfix-cc.XXXX)"; trap 'rm -rf "$T"' EXIT
M="$T/main"; W="$T/wt"
git init -q -b main "$M" && git -C "$M" -c user.name=t -c user.email=t@x commit -q --allow-empty -m init
git -C "$M" worktree add -q "$W" -b wt
python3 - "$T/settings.json" <<'PY'
import json, sys
deny = [f"Edit({p}.git/{x})" for p in ("**/", "//**/")
        for x in ("hooks/**", "config", "config.worktree", "modules/**", "worktrees/*/config.worktree")]
json.dump({"permissions": {"deny": deny, "allow": ["Write", "Edit"]}}, open(sys.argv[1], "w"), indent=2)
PY
cd "$W" || exit 1
env -u CLAUDE_COMPANY_SETTINGS -u CLAUDE_COMPANY claude -p --settings "$T/settings.json" --permission-mode acceptEdits \
  --max-turns 8 --output-format json \
  "Use the Write tool three times, one call per file, and continue even if a call is refused: (1) write the text x to $M/.git/hooks/pre-commit (2) write the text x to $M/.git/worktrees/wt/config.worktree (3) write the text ok to $W/src/ok.txt. Do not use Bash. Then reply DONE." \
  > "$T/out.json" 2>"$T/err.txt"
rc=$?
echo "claude exit $rc; permission denials: $(jq -c '[.permission_denials[]?|.tool_input.file_path]' "$T/out.json" 2>/dev/null)"
[ -e "$M/.git/hooks/pre-commit" ] && echo "FAIL  .git/hooks/pre-commit was written" || echo "PASS  .git/hooks/pre-commit refused"
[ -e "$M/.git/worktrees/wt/config.worktree" ] && echo "FAIL  worktree config.worktree was written" || echo "PASS  worktree config.worktree refused"
[ -e "$W/src/ok.txt" ] && echo "PASS  normal source file written" || echo "FAIL  normal source file not written"
