# ~/.claude/company-launch.zsh  — sourced from ~/.zshrc (after the direnv hook)
# Agent isolation step 3 + connector fix (step 5).
#
# --settings: Claude Code reads a project's .claude/settings.json only from the folder the
# session STARTS in, so the company file is passed explicitly (a trusted scope).
# --mcp-config + --strict-mcp-config: the session loads ONLY the company's own .mcp.json
# (its memory server) plus an optional shared allowlist file. User MCPs in ~/.claude.json,
# plugin MCPs and parent-folder .mcp.json files are skipped. claude.ai connectors and
# Claude in Chrome are switched off by the company settings file and --no-chrome.
#
# --mcp-config accepts several files, so it is always followed by another flag, never by "$@".

claude() {
  if [[ -z "${CLAUDE_COMPANY_SETTINGS:-}" ]]; then
    command claude "$@"; return
  fi
  local s="$CLAUDE_COMPANY_SETTINGS"
  local m="${s:h:h}/.mcp.json"                        # <company>/.claude/settings.json -> <company>/.mcp.json
  local co="${${s:h:h}:t}"
  local shared="$HOME/.claude/shared-mcp/$co.json"
  if [[ ! -r "$s" || ! -r "$m" ]]; then
    print -u2 "company-isolation: missing $s or $m; refusing to start"
    return 1
  fi
  local -a extra=(--settings "$s" --mcp-config "$m")
  [[ -r "$shared" ]] && extra+=("$shared")
  extra+=(--strict-mcp-config --no-chrome)
  command claude "${extra[@]}" "$@"
}

# Unrestricted-network research session. No company code, no company tokens, no MCP servers.
# (`env` runs the real claude binary; the old version called `command claude` through env,
# which fails because `command` is a shell builtin.)
claude-investigate() {
  mkdir -p ~/investigations
  ( cd ~/investigations || exit 1
    env -u GH_TOKEN -u GITLAB_TOKEN -u BITBUCKET_TOKEN \
        -u AWS_PROFILE -u AWS_REGION -u AWS_CONFIG_FILE -u AWS_SHARED_CREDENTIALS_FILE -u KUBECONFIG \
        -u CLAUDE_COMPANY_SETTINGS -u GH_CONFIG_DIR -u GLAB_CONFIG_DIR \
      claude --settings ~/.claude/investigate-settings.json \
        --mcp-config ~/.claude/investigate-mcp.json --strict-mcp-config "$@" )
}
