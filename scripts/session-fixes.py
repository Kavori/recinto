#!/usr/bin/env python3
"""Git and CI fixes for company sessions, applied to every company in company-map.json.

For hand-built installs that keep the company map, settings and launcher under ~/.claude (the
layout install.sh replaced). Installs made with install.sh get most of this through
repo_git_write, ci_jobs, the git orgs and a re-run of install.sh.

  python3 session-fixes.py [--company CO ...] [--ci-policy FILE]     dry run (writes nothing)
  APPLY=1 python3 session-fixes.py ...                                apply, with backups
  python3 session-fixes.py rollback TS                                show the restore; APPLY=1 to do it

What it does (each part is idempotent; a second run reports 0 changes):
  1. user settings: deny `glab mr merge*` and `gh pr merge*`, remove any merge allow, and make sure
     the ci-guard PreToolUse hook (onFailure: block) is installed.
  2. ci-guard.py installed next to the company guard (hooks dir).
  3. company-map.json: companies.<co>.ci_jobs from --ci-policy, only for companies that have no
     ci_jobs yet (existing policies are kept as they are).
  4. each company's settings: allowWrite for every own repository's .git (fetch, commit from
     worktrees), denyWrite for .git/hooks, .git/config, .git/config.worktree, .git/modules,
     .git/worktrees/<n>/config.worktree, plus any absolute core.hooksPath or include.path target
     that lies inside a company folder. Merge allow rules are removed.
  5. launcher: a per-session include of ~/.config/git/company/<co>.gitconfig (GIT_CONFIG_COUNT).
  6. gh: the launcher sets GH_CONFIG_DIR=~/.cache/gh-company/<co> for each session (~/.config/gh is
     denied in the sandbox), the folder is seeded with a config.yml without tokens (gh reads
     GH_TOKEN from the env), and it is added to the company's allowWrite.
  8. tool permissions: Edit denies for .git hooks, config, config.worktree and modules (relative
     and //** absolute forms, so linked worktrees' gitdirs are covered). The sandbox only covers
     Bash; Edit rules also stop the Write tool. Dead Write(...) denies in the user and company
     settings become Edit(...). Write(...) denies committed in the company's repositories are
     mirrored as Edit(**/<path>) at company level (except state.json rules); repo files are not changed.
  9. SessionStart preamble hook (--preamble-hook, default ~/.claude/hooks/memory-preamble.sh): gated
     so company sessions other than personal get no personal-memory preamble (they run
     memory-preamble-<co>.sh instead when it exists). The launcher exports CLAUDE_COMPANY=<co>.
  7. --https-orgs FILE ({"<co>": {"github.com": ["Org"]}}): SSH remotes of those orgs use HTTPS
     with the company token inside Claude sessions only: insteadOf + a credential helper that reads
     the token env var go to ~/.config/git/company/<co>.session.gitconfig, which the launcher adds
     as one more GIT_CONFIG_COUNT entry. ~/.gitconfig never includes it (its includeIf entries load
     <co>.gitconfig), so git outside sessions keeps using SSH. <co>.gitconfig is not changed. Added only when the company already has the token file in
     ~/.company-env/<co>/, its .envrc exports the variable, the sandbox allows the host, and no
     other company's gitconfig claims the org. Otherwise it is reported as pending.
     SSH remotes of every company are listed with their status.

  10. --company-bin DIR: DIR/<co>/<tool> files are installed in ~/.claude/company-bin/<co>/ (sessions
     can read and run them, not change them: Edit(~/.claude/company-bin/**) deny in every company),
     and the launcher puts that folder first on PATH for the company's sessions.
  11. --envrc-exports FILE ({"<co>": [["VAR", "file"], ...]}): the company .envrc exports VAR from
     ~/.company-env/<co>/<file> only when that file exists. Changed .envrc files are re-allowed with
     `direnv allow` (also on rollback).
  12. --orca-runtime-read (off by default): the Orca runtime file (--orca-file) becomes readable in
     every company's sandbox (allowRead for that one file; write and Edit denied). The rest of the
     folder stays denied. The user-level Read(...) deny for the folder is left as it is, so the
     Read tool stays blocked there; Bash can read the file.
  13. --orca-helper: installs orca-session (from orca-session.in next to this script or in ../lib) as
     ~/.claude/company-bin/<co>/orca-session for every company. It lists Orca worktrees, creates one,
     or opens a Claude session (brief as the opening prompt), only for repositories inside that
     company's folders, through the Orca CLI with a clean environment; nothing else is passed on.
     The company settings get: sandbox.excludedCommands for that exact absolute path (Claude Code runs
     only that plain command outside the sandbox; compound commands, pipes, redirects, $(...), env
     prefixes and the bare name stay sandboxed), an ask rule for it and for the bare name (Claude asks
     every time), denyWrite + Edit deny for ~/.claude/company-bin. The Orca folder stays denied for
     everything else; the helper reads the runtime file itself and never prints the auth token.

  14. --gh-actions-logs: every company whose sandbox allows github.com also gets the host that serves
     GitHub Actions run logs (gh run view --log / --log-failed / --job --log: api.github.com answers
     302 to results-receiver.actions.githubusercontent.com). Job logs fetched with `gh api
     .../jobs/<id>/logs` go to *.blob.core.windows.net, which stays closed.

  15. --worktree-git: git worktree add / prune and new branches work in sessions while .git/config,
     hooks and modules stay locked. The launcher adds two session-only git settings
     (GIT_CONFIG_COUNT): branch.autoSetupMerge=false, so `git worktree add -b x origin/y` and
     `git checkout -b x origin/y` don't fail trying to record an upstream in .git/config, and
     push.default=current, so `git push` pushes the current branch to the same name without a
     recorded upstream (`push -u` still pushes and only warns that it can't record it; `branch -u`
     and `--track` still fail). The per-worktree .git/worktrees/<n>/config.worktree denyWrite is
     kept only in repositories with extensions.worktreeConfig on: without it git never reads those
     files (extensions are read only from the locked .git/config), and a stale entry blocks
     `git worktree prune` and re-adding a worktree of that name. Existing entries for other
     repositories, and for worktrees that no longer exist, are removed.

  16. --husky-scope: the hook-planting deny for .husky covers the repository roots only. The user-level
     Edit(//**/.husky/**) (Claude Code also turns Edit denies into sandbox write denies) matched
     node_modules/**/.husky too, so pnpm/npm installs failed with EPERM. Every company instead gets
     Edit(//<checkout>/.husky/**) for each main checkout and Edit(//<folder>/*/.husky/**) for each
     folder that holds linked worktrees (so new worktrees there are covered). Stale entries inside
     the company's folders are removed. Re-run after adding a repository in a new place.
  17. --env-templates: wildcard env denies (Edit(**/.env.*), also when mirrored from committed
     Write(./.env.*)) become an explicit list of secret env files (ENV_DENY), the same in every
     company, so .env.example / .env.sample / .env.template stay editable. Committed repo Read/Edit
     denies on .env.* are reported, not changed (deny rules in repositories always win).
  18. --nested-envrc: a .envrc below a company folder shadows the company .envrc (direnv loads only
     the nearest one). When it lacks the isolation exports the company .envrc sets
     (CLAUDE_COMPANY_SETTINGS, GH_CONFIG_DIR, GLAB_CONFIG_DIR), those exact lines are appended, and the
     file is re-allowed with `direnv allow`. Nothing is deleted. One that uses source_up is left alone;
     one committed in a repository (an upstream project's own .envrc) is only reported.
  19. --crisol-helpers: installs crisol-sync.in and branch-upstream.in (next to this script or in ../lib)
     as ~/.claude/company-bin/<co>/crisol-sync and .../branch-upstream for every company, mode 555,
     set up like orca-session: sandbox.excludedCommands for each exact absolute path, ask rules for
     the path and the bare name, denyWrite + Edit deny for ~/.claude/company-bin. Both refuse a
     repository outside the session's own company (CLAUDE_COMPANY, realpath).
     crisol-sync: --check by default, --write to write, --force only with --write; it runs the
     installed Crisol copy (--crisol-templates, default ~/.claude/skills/crisol-bootstrap/templates,
     which gets denyWrite + Edit deny in every company, since that code runs outside the sandbox),
     never the repository's copy, never git; refuses symlinked or hard-linked targets and any
     --source outside the templates folder. Writes under .claude/skills are a built-in sandbox deny,
     so write mode can't run inside a session otherwise.
     branch-upstream BRANCH [--repo REPO] [--dry-run]: sets only branch.<b>.remote=origin and
     branch.<b>.merge=refs/heads/<b>, with git config --file on the repository's config (no other
     key, remote or file), and prints before/after. .git/config stays read-only for sessions.
  20. Round 10 (no new flag; carried by items 2 and 19): ci-guard asks for a $VAR / ${X} / $( ) command
     word only when it could start CI work (no arguments, or gh/glab, `gh workflow`, `glab ci` ... in
     its place would make a CI verb or a non-GET api call); $X/path and a $X set to a literal earlier
     in the command are judged by what they name. An interpreter (python3, node, ruby, perl ...)
     reading a heredoc that only mentions gh/glab as text no longer asks; one whose body can start a
     process (subprocess, os.system, child_process, system(, backticks ...) still does, as do shells,
     eval, xargs, ssh, source. The helpers' "ran inside the sandbox" message now says that a session
     started before the helper was installed must be restarted (sandbox exceptions load at start).
     --env-templates also reports, per repository, tracked files a committed Read(./.env.*) makes
     unreadable (git status/diff then print "Operation not permitted" and lint-staged, the husky
     pre-commit, fails) and expo lint scripts without EXPO_NO_DOTENV=1 (@expo/env stops on EPERM
     for the denied .env), each with the proposed repository change. Repositories are not edited.
  21. --env-reads (round 11): the secret-file denies move from the repositories into every company's
     settings, so a repository's committed Read(./.env.*) can be removed. Read and Edit denies for the
     names that are never committed (SECRET_FILES: .env, .env.local, .env.*.local, .dev.vars,
     .dev.vars.local, .env.keys, firebase-adminsdk-*.json, serviceAccount*.json, AuthKey_*.p8), and
     for each untracked secret-looking file found in a checkout or worktree (.env.<x>, .dev.vars.<x>,
     local.yaml/yml; not .example/.sample/.template ...): Read(//<path>) and Edit(//<path>). Tracked
     files (.env.example, Expo's public .env.development/.env.production, .dev.vars.example) stay
     readable, so git status, lint-staged and expo lint work. A tracked file that matches the secret
     list is reported. Stale per-file rules are removed. Re-run after adding a secret file elsewhere.
     Committed repository permission rules are reported with the proposed change (repos unchanged).
  22. --pnpm-locks: pnpm 11+ keeps its process locks in $XDG_RUNTIME_DIR or /tmp
     (pnpm-store-operation-locks-<uid>, pnpm-dir-locks-<uid>, pnpm-modules-swaps-<uid>,
     pnpm-verify-deps-install-locks-<uid>); the sandbox can't write /tmp, so install, lint, test and
     typecheck stopped on ERR_PNPM_STORE_DIR_OPEN_OPERATION_LOCK. The user allowWrite gets exactly those
     four folders (/tmp and /private/tmp spellings), created 0700 on apply. The store itself
     (~/Library/pnpm) was already writable. Files a package ships under .vscode/, .idea/ or
     .claude/settings*.json stay a built-in sandbox deny (install those packages outside the session).
  23. --watchman-off: a `watchman` stub in every company's company-bin (first on the session PATH) that
     exits 1, so jest and metro use their own crawler instead of stopping on the sandbox's fchmod EPERM
     in watchman's state folder. The state folder is not opened: a watchman daemon runs outside the
     sandbox and its triggers run commands there.
  24. --crisol-artifacts: Edit allow rules for Crisol's own artifact folders (docs/ai/features/**,
     docs/ai/records/**, docs/ai/debt/**, docs/ai/lessons-index.md), so background subagents (analyzer,
     curator) can write analysis-N.md and lessons.md without a prompt they can't show. state.json and
     evidence stay with Crisol's guard hook; .claude/skills stays a built-in protected path.
  25. orca-session (with --orca-helper): `create` copies the main checkout's generated .husky/_ into the
     new worktree when core.hooksPath is .husky/_ (or .husky), so hooks run in worktrees without husky
     writing the locked .git/config; `hooks WORKTREE` does the same for an existing worktree.
  26. --company-allows FILE (round 12): the repositories' own allow lists move into the company
     settings. FILE maps company -> {source repo -> [rules]}; every rule is checked first: only
     Bash(<command>) with a fixed command word, mcp__<server>__<tool> without wildcards, and bare
     Read/Glob/Grep. Bare Read/Glob/Grep become Read(//<folder>/**) for the company's own folders (a
     nested company's folder is left out), so they never reach another company. Rules for merges, push,
     reset, rm, sudo, cloud and cluster tools, shells, curl/ssh and Edit/Write/WebFetch are refused.
     Deny and ask rules still win over allow; the report names every allow an ask or deny overlaps.
     Rules are only added: to take one back, delete it from the company settings by hand.
  27. --guard-denies (round 12): company Bash denies that restore the guardrails the repositories'
     permissions blocks carried: recursive force rm (rm -rf, -fr, -Rf, -fR, -r -f, -f -r, the long
     options) and git reset --hard. --guard-skip CO leaves a company out. Only deny rules are added.
  28. --scope-guard-globs (round 13): replace Edit(//**/.claude/settings*.json) and Edit(//**/.envrc)
     in the user and company settings with per-folder rules at company checkouts and worktrees,
     skipping node_modules, the pnpm store and tmp. Those broad rules became sandbox write denies
     and broke pnpm install when a package shipped .claude/settings.local.json. Claude Code's
     built-in protected paths for .idea/ and .vscode/ still cannot be overridden (install those
     packages outside the session).
  29. --golangci-cache (round 13): each company session gets GOLANGCI_LINT_CACHE at
     ~/.cache/company-isolation/<co>/golangci-lint, that folder is created 0700, and it is on the
     company's sandbox allowWrite, so golangci-lint can write its cache instead of ~/Library/Caches/
     golangci-lint.
  30. --cryptospace-core-pytest (round 14): Cryptospace only. Installs lib/core-pytest.in as
     ~/.claude/company-bin/cryptospace/core-pytest (mode 555). It runs only the backend/core
     local.yml compose test (`docker compose --project-directory <checkout> -f <generated>
     run --rm -T --no-deps django pytest` plus allowlisted pytest args). The company settings
     get sandbox.excludedCommands for that exact absolute path (and `path *`), ask rules for
     the path and the bare name, denyWrite + Edit deny for ~/.claude/company-bin, and
     Read/Edit denies for **/.envs/** (cookiecutter-django local env). Env files are read from
     the main checkout via absolute env_file paths in a 0700 cache compose file; they are never
     copied into the worktree, and the helper never prints their values. A Docker socket is
     effectively host-root (a container can mount the host filesystem); this is narrower than
     sandbox.network.allowUnixSockets or excluding docker/just from the sandbox. Other companies
     are left alone. Restart the Cryptospace session after applying.
  31. --ops-role --ops-config FILE (round 15): the ops role per company listed in FILE.
     ~/.claude/company-bin/<co>/ops-claude (555) starts Claude Code through the company launcher in
     acceptEdits mode with <company>/.claude/ops-settings.json (444): the company settings with the
     ops overlay (read-only kubectl/aws allows, mutating and secret denies, credential folders
     closed except the read-only pointers, the ops-guard PreToolUse hook, no coder allow lists), and
     appends the role file ops.md. FILE holds pointers only: a read-only kubeconfig file name in
     ~/.company-env/<co> (never the full `kubeconfig` unless accept_full) with its context and API
     hosts, and an AWS profile whose role is not admin. Nothing creates kubeconfigs, identities or
     tokens. The company settings get Edit and denyWrite rules for the ops settings file.
  32. --cryptospace-core-just (round 16): Cryptospace only. Installs lib/core-just.in as
     ~/.claude/company-bin/cryptospace/core-just (mode 555) for backend/core's DB-backed just
     recipes: `manage check`, `manage makemigrations --check` (run with --dry-run), `schema-v4`,
     `schema-v4-check` and `pytest` (full suite or allowlisted args), each as one `docker compose
     run --rm -T --no-deps django ...` against a generated compose whose cardholder_network is the
     external --core-network (default core_cardholder_network), so it reuses the running core
     stack's postgres and redis and never starts its own. `core-just capture KIND ID -- CMD` writes
     Crisol evidence (red, green, verify/gate, suite) like crisol-capture, with env values
     redacted. Same settings shape as round 14 (excludedCommands for the exact path, ask rules,
     company-bin denyWrite + Edit deny) plus Read/Edit denies for .envs in relative (**/.envs/**)
     and absolute (//**/.envs/**) forms. Independent of every other flag, so it can run alone with
     the --no-* flags. Restart the Cryptospace session after applying.
  33. --ops-role exec (round 18): Cryptospace only. An "exec" block in the --ops-config entry
     ({"kubeconfig": "kubeconfig-exec", "context": "cryptospace-exec", "namespace": "cryptospace"})
     turns kubectl exec into that one namespace from a hard deny into an ask: it installs
     ~/.claude/company-bin/cryptospace/ops/kubectl-exec (555, lib/kubectl-exec.in, pinned to the
     separate exec kubeconfig, context and namespace) and ops/exec.json (444), and the ops settings
     get an ask rule and sandbox.excludedCommands for the wrapper's exact path, the ops-guard hook
     gets --exec-config (it answers "ask" for the one accepted shape and refuses every other form),
     and the exec kubeconfig gets Read/Edit denies. The normal Cryptospace settings get Bash denies
     for the wrapper plus Read/Edit denies and denyRead for the exec kubeconfig, so wall sessions
     never use it. Raw `kubectl exec` stays denied everywhere; every other write verb stays denied.
     Nothing creates the exec ServiceAccount, Role or token (ops/cryptospace/exec-serviceaccount.yaml
     is NOT applied; it is a cluster change that needs Enrique's own yes). Without the exec
     kubeconfig the wrapper fails closed. Other companies (CINCEL) are unchanged.
  34. --orca-status (round 19): installs lib/orca-status.in as ~/.claude/company-bin/<co>/orca-status
     (mode 555) for every company. READ-ONLY: it runs only `orca terminal list`, `orca agent list`
     and `orca worktree list`, reads ~/.claude/sessions/*.json and runs `ps`, then lists this
     company's Orca terminals per worktree as live, busy, no-claude, orphaned, disconnected,
     mismatch or unknown, and says which tab to reuse (or the `claude --continue` command for a new
     tab in the same worktree). It never kills, closes, sends or writes anything and never prints
     terminal previews, session ids, tokens or env values. Same settings shape as orca-session:
     sandbox.excludedCommands for the exact path (and `path *`), ask rules for the path and the bare
     name, denyWrite + Edit deny for ~/.claude/company-bin. Independent of every other flag.

Nothing else is changed: deny rules, tokens, cloud identities and repository files stay as they are.
Paths can be changed with --map, --user-settings, --launcher, --hooks-dir, --gitconfig-dir.
"""
import argparse, datetime, difflib, json, os, shutil, subprocess, sys

HOME = os.path.expanduser("~")
HOME_REAL = os.path.realpath(HOME)
SUF = "bak-sessfix"
MERGE_DENY = ["Bash(glab mr merge*)", "Bash(gh pr merge*)"]
PRUNE = {"node_modules", ".venv", "venv", "vendor", ".terraform", "Pods", ".next"}
ANCHOR = "  extra+=(--strict-mcp-config --no-chrome)\n"
BLOCK = ("  # this company's git rules (HTTPS + token helper for its orgs only) for every git call in\n"
         "  # the session, also outside the company folder (scratchpad, $TMPDIR clones). local -x: only\n"
         "  # the claude process gets it. Other companies' orgs get no helper, so no token crosses.\n"
         "  local gcf=\"$HOME/.config/git/company/$co.gitconfig\"\n"
         "  if [[ -r \"$gcf\" && -z \"${GIT_CONFIG_COUNT:-}\" ]]; then\n"
         "    local -x GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0=\"$gcf\"\n"
         "  fi\n")


GH_SEED = ("# gh config for company sessions (GH_CONFIG_DIR). No tokens here: gh reads GH_TOKEN from the env.\n"
           "version: \"1\"\ngit_protocol: https\nprompt: disabled\n")
GH_BLOCK = ("  # gh: per-company config folder; ~/.config/gh is denied in the sandbox (token comes from GH_TOKEN)\n"
            "  local -x GH_CONFIG_DIR=\"$HOME/.cache/gh-company/$co\"\n")
GIT_EDIT_DENY = [f"Edit({p}.git/{x})" for p in ("**/", "//**/")
                 for x in ("hooks/**", "config", "config.worktree", "modules/**", "worktrees/*/config.worktree")]
SESSION_BLOCK = ("  # session-only git rules (<co>.session.gitconfig): HTTPS rewrites for this company's orgs that\n"
                 "  # must not apply outside Claude sessions (~/.gitconfig never includes this file)\n"
                 "  local sgcf=\"$HOME/.config/git/company/$co.session.gitconfig\"\n"
                 "  if [[ -r \"$sgcf\" ]]; then\n"
                 "    local gn=\"${GIT_CONFIG_COUNT:-0}\"\n"
                 "    local -x GIT_CONFIG_COUNT=$((gn + 1)) \"GIT_CONFIG_KEY_$gn=include.path\" \"GIT_CONFIG_VALUE_$gn=$sgcf\"\n"
                 "  fi\n")
CO_BLOCK = "  local -x CLAUDE_COMPANY=\"$co\"   # read by SessionStart hooks (no personal preamble in company sessions)\n"
PREAMBLE_GATE = """# company sessions: the personal-memory preamble belongs to the personal company only.
# CLAUDE_COMPANY comes from the claude launcher; CLAUDE_COMPANY_SETTINGS from the company .envrc.
co="${CLAUDE_COMPANY:-}"
if [ -z "$co" ] && [ -n "${CLAUDE_COMPANY_SETTINGS:-}" ]; then
  co="$(basename "$(dirname "$(dirname "$CLAUDE_COMPANY_SETTINGS")")")"
fi
if [ -n "$co" ] && [ "$co" != personal ]; then
  own="$HOME/.claude/hooks/memory-preamble-$co.sh"
  [ -x "$own" ] && exec "$own"
  exit 0
fi
"""
GH_ANCHOR = '  command claude "${extra[@]}" "$@"\n'
BIN_BLOCK = ("  # company tools (~/.claude/company-bin/<co>, read-only for sessions) first on PATH\n"
             "  [[ -d \"$HOME/.claude/company-bin/$co\" ]] && local -x PATH=\"$HOME/.claude/company-bin/$co:$PATH\"\n")
ORCA_FILE = "~/Library/Application Support/orca/orca-runtime.json"
ORCA_CLI = "/Applications/Orca.app/Contents/Resources/bin/orca"
GH_LOG_HOSTS = ["results-receiver.actions.githubusercontent.com"]
HUSKY_ALL = "Edit(//**/.husky/**)"
# Never include .env.example (or other template suffixes), .env.development or .env.production:
# Expo's public files and examples are often tracked, and a wildcard deny makes git status EPERM.
ENV_DENY = [f"Edit(**/{n})" for n in (".env", ".env.local", ".env.*.local", ".env.prod",
                                      ".env.dev", ".env.staging", ".env.stage", ".env.test",
                                      ".env.qa", ".env.preview", ".env.ci", ".env.keys", ".env.vault")]
PUBLIC_ENV_NAMES = (".env.development", ".env.production")
SECRET_FILES = (".env", ".env.local", ".env.*.local", ".dev.vars", ".dev.vars.local", ".env.keys",
                "firebase-adminsdk-*.json", "serviceAccount*.json", "AuthKey_*.p8")
SECRET_DENY = [f"{t}(**/{n})" for n in SECRET_FILES for t in ("Read", "Edit")]
TEMPLATE_SUFFIXES = (".example", ".sample", ".template", ".tmpl", ".dist", ".defaults", ".schema")
PNPM_LOCK_DIRS = ("pnpm-store-operation-locks", "pnpm-dir-locks", "pnpm-modules-swaps", "pnpm-verify-deps-install-locks")
CRISOL_ALLOW = ["Edit(**/docs/ai/features/**)", "Edit(**/docs/ai/records/**)", "Edit(**/docs/ai/debt/**)",
                "Edit(**/docs/ai/lessons-index.md)"]
WATCHMAN_STUB = """#!/bin/sh
# company sessions (session-fixes --watchman-off): watchman is off. The sandbox blocks its state folder
# (fchmod EPERM), and a watchman daemon runs outside the sandbox. jest and metro fall back to their own
# crawler when this exits non-zero. Outside Claude sessions the real watchman is used.
echo "watchman: off in company Claude sessions (sandbox); jest and metro use their own crawler (jest --no-watchman)" >&2
exit 1
"""
ISOLATION_EXPORTS = ("CLAUDE_COMPANY_SETTINGS", "GH_CONFIG_DIR", "GLAB_CONFIG_DIR")
NESTED_ENVRC_HEAD = "# company isolation (session-fixes): exports of the company .envrc, which this .envrc shadows\n"
GIT_DEFAULTS_BLOCK = ("  # session-only git defaults: .git/config is read-only in sessions, so new branches record no\n"
                      "  # upstream (worktree add -b / checkout -b from origin/x would fail) and git push pushes the\n"
                      "  # current branch to the same name\n"
                      "  local gd=\"${GIT_CONFIG_COUNT:-0}\"\n"
                      "  local -x GIT_CONFIG_COUNT=$((gd + 2)) \"GIT_CONFIG_KEY_$gd=branch.autoSetupMerge\" \"GIT_CONFIG_VALUE_$gd=false\" \\\n"
                      "    \"GIT_CONFIG_KEY_$((gd + 1))=push.default\" \"GIT_CONFIG_VALUE_$((gd + 1))=current\"\n")


KUBE_MUTATE = ("apply", "create", "delete", "edit", "patch", "replace", "scale", "autoscale", "rollout", "exec",
               "attach", "cp", "port-forward", "proxy", "run", "expose", "label", "annotate", "taint", "drain",
               "cordon", "uncordon", "set", "debug", "certificate", "plugin")
OPS_DENY = ([f"Bash(kubectl {v}*)" for v in KUBE_MUTATE] + [f"Bash(kubectl * {v} *)" for v in KUBE_MUTATE]
            + ["Bash(kubectl get secret*)", "Bash(kubectl get secrets*)", "Bash(kubectl * get secret*)",
               "Bash(kubectl get * secret*)", "Bash(kubectl describe secret*)", "Bash(kubectl * describe secret*)",
               "Bash(kubectl config use-context*)", "Bash(kubectl config set*)", "Bash(kubectl config view*)"]
            + [f"Bash(kubectl * {f}*)" for f in ("--kubeconfig", "--context", "--token", "--as", "--server", "--raw",
                                                  "--user", "--cluster", "--insecure-skip-tls-verify")]
            + ["Bash(aws secretsmanager get-secret-value*)", "Bash(aws secretsmanager batch-get-secret-value*)",
               "Bash(aws ssm get-parameter*)", "Bash(aws sts get-session-token*)", "Bash(aws sts get-federation-token*)",
               "Bash(aws sts assume-role*)", "Bash(aws ecr get-login*)", "Bash(aws eks get-token*)",
               "Bash(aws kms decrypt*)", "Bash(aws configure*)", "Bash(aws sso*)", "Bash(aws login*)",
               "Bash(aws * --profile*)", "Bash(aws * --endpoint-url*)"]
            + ["Bash(git push*)", "Bash(git merge*)", "Bash(gh pr merge*)", "Bash(glab mr merge*)"])
OPS_ALLOW_KUBE = ["Bash(kubectl get *)", "Bash(kubectl describe *)", "Bash(kubectl logs *)", "Bash(kubectl top *)",
                  "Bash(kubectl version*)", "Bash(kubectl api-resources*)", "Bash(kubectl-ro)", "Bash(kubectl-ro *)"]
OPS_ALLOW_AWS = ["Bash(aws * describe-*)", "Bash(aws * list-*)", "Bash(aws * get-*)", "Bash(aws s3 ls*)",
                 "Bash(aws logs tail *)", "Bash(aws logs filter-log-events *)"]
OPS_SAFE = r"[A-Za-z0-9._@+/-]+"
OPS_EXEC = {"cryptospace": "cryptospace"}   # round 18: company -> the one namespace kubectl exec may target
EXEC_WRAPPER = "kubectl-exec"
OPS_AUDIT_DIR = os.path.join(HOME, ".claude", "ops-audit")


def ops_check(co, cfg, env_dir):
    """Validate one company's ops pointers; returns (kube, aws) dicts or None each."""
    import re
    if not isinstance(cfg, dict) or set(cfg) - {"kube", "aws", "exec"}:
        die(f"--ops-config {co}: only kube, aws and exec keys")
    kube, aws, ex = cfg.get("kube"), cfg.get("aws"), cfg.get("exec")
    if kube is not None:
        if not isinstance(kube, dict) or set(kube) - {"kubeconfig", "context", "api_hosts", "accept_full"}:
            die(f"--ops-config {co}.kube: kubeconfig, context, api_hosts (accept_full)")
        kc = kube.get("kubeconfig", "")
        if not re.fullmatch(r"[A-Za-z0-9._-]+", kc) or kc.startswith("."):
            die(f"--ops-config {co}.kube.kubeconfig: a file name in {tilde(os.path.join(env_dir, co))}")
        if kc == "kubeconfig" and kube.get("accept_full") is not True:
            die(f"--ops-config {co}.kube: the full company kubeconfig is not a read-only identity "
                "(build kubeconfig-readonly from the read-only ServiceAccount; see docs/ops-role.md)")
        if not re.fullmatch(OPS_SAFE, kube.get("context", "")):
            die(f"--ops-config {co}.kube.context missing or unsafe")
        hosts = kube.get("api_hosts", [])
        if not isinstance(hosts, list) or not all(isinstance(h, str) and re.fullmatch(r"[A-Za-z0-9.-]+", h) for h in hosts):
            die(f"--ops-config {co}.kube.api_hosts: a list of host names")
    if aws is not None:
        if not isinstance(aws, dict) or set(aws) - {"profile", "config", "hosts"}:
            die(f"--ops-config {co}.aws: profile, config, hosts")
        if not re.fullmatch(r"[A-Za-z0-9._-]+", aws.get("profile", "")):
            die(f"--ops-config {co}.aws.profile missing or unsafe")
        cf = aws.get("config", "")
        if not re.fullmatch(r"[A-Za-z0-9._-]+", cf) or cf.startswith("."):
            die(f"--ops-config {co}.aws.config: a file name in {tilde(os.path.join(env_dir, co))}")
        hosts = aws.get("hosts", [])
        if not isinstance(hosts, list) or not all(isinstance(h, str) and re.fullmatch(r"[A-Za-z0-9.*-]+", h) for h in hosts):
            die(f"--ops-config {co}.aws.hosts: a list of host names")
        role = aws_profile_role(os.path.join(env_dir, co, cf), aws["profile"])
        if role and re.search(r"admin|poweruser|fullaccess|owner", role, re.I):
            die(f"--ops-config {co}.aws: profile {aws['profile']} uses role {role}, which is not read-only")
    if ex is not None:
        if co not in OPS_EXEC:
            die(f"--ops-config {co}.exec: kubectl exec is only for {', '.join(sorted(OPS_EXEC))} (round 18); "
                "another company needs its own round and Enrique's yes")
        if not isinstance(ex, dict) or set(ex) != {"kubeconfig", "context", "namespace"}:
            die(f"--ops-config {co}.exec: exactly kubeconfig, context, namespace")
        kc = ex.get("kubeconfig", "")
        if not isinstance(kc, str) or not re.fullmatch(r"[A-Za-z0-9._-]+", kc) or kc.startswith("."):
            die(f"--ops-config {co}.exec.kubeconfig: a file name in {tilde(os.path.join(env_dir, co))}")
        if kc == "kubeconfig" or kc == (kube or {}).get("kubeconfig") or kc == (aws or {}).get("config"):
            die(f"--ops-config {co}.exec.kubeconfig: a separate exec-only kubeconfig (not the full company "
                "kubeconfig, not the read-only one)")
        if not isinstance(ex.get("context"), str) or not re.fullmatch(OPS_SAFE, ex["context"]) \
                or ex["context"] == (kube or {}).get("context"):
            die(f"--ops-config {co}.exec.context missing, unsafe or the read-only context")
        if ex.get("namespace") != OPS_EXEC[co]:
            die(f"--ops-config {co}.exec.namespace: only {OPS_EXEC[co]}")
    return kube, aws, ex


def aws_profile_role(path, profile):
    """sso_role_name or role_arn of a profile (no other keys are read); None when unknown."""
    if not os.path.isfile(path):
        return None
    cur = None
    for line in open(path):
        t = line.strip()
        if t.startswith("["):
            cur = t.strip("[]").strip()
            continue
        if cur in (f"profile {profile}", profile) and "=" in t:
            k, v = (x.strip() for x in t.split("=", 1))
            if k in ("sso_role_name", "role_arn"):
                return v
    return None


def exec_rules(env_dir, co, ex, wrapper):
    """Round 18. (wall denies, wall denyRead, ops ask, ops excludedCommands, exec kubeconfig Read/Edit denies)."""
    kp = tilde(os.path.join(env_dir, co, ex["kubeconfig"]))
    return ([f"Bash({wrapper}*)", f"Bash({EXEC_WRAPPER}*)"], [kp], [f"Bash({wrapper}*)"], [wrapper, wrapper + " *"],
            [f"Read({kp})", f"Edit({kp})", f"Edit({kp}.expires)"])


OPS_NEVER_NO_EXEC = "rollout, exec, port-forward, run"
OPS_NEVER_EXEC = "rollout, port-forward, run, and no exec except the approved kubectl-exec below"


def ops_role_text(src, co, ex, wrapper):
    """ops.md for one company. Without exec the text is exactly the round 15 role file."""
    if not ex:
        return src.replace("@CO@", co).replace("@EXEC_NEVER@", OPS_NEVER_NO_EXEC).replace("@EXEC_SECTION@\n", "")
    ns = ex["namespace"]
    section = (
        f"## kubectl exec ({ns} only, Enrique approves each exact command)\n\n"
        f"Exec into `{ns}` is possible with a separate exec identity, never with `kubectl exec`:\n\n"
        "```sh\n"
        f"{wrapper} --status\n"
        f"{wrapper} -n {ns} [-c CONTAINER] [-i] deploy/NAME -- COMMAND [ARGS...]\n"
        "```\n\n"
        "* Write the wrapper's absolute path as above, with `-n " + ns + "`. The call must be the whole Bash\n"
        "  command: no `;`, `&&`, `|`, redirections, `$VAR`, `$(...)`, globs, `~`, `env`, `sh -c` or `timeout`.\n"
        "  Quote the command's arguments; put Python for `manage.py shell` in one quoted heredoc\n"
        "  (`-i ... -- python manage.py shell <<'PY'` ... `PY`) and nothing after the closing line.\n"
        "* Every call is an ask. Show Enrique the exact command (with the heredoc) in the plan first, and run\n"
        "  only the command he approved, character for character. Read first; write only after his yes.\n"
        "* If it says exec is off (no exec kubeconfig, or the token expired), stop and report it. Never look\n"
        "  for another identity or kubeconfig.\n"
        "* Each call leaves an audit line (target, container, command words, no stdin) in\n"
        f"  ~/.claude/ops-audit/{co}-exec.log; also add the KHQ audit line.\n\n")
    return src.replace("@CO@", co).replace("@EXEC_NEVER@", OPS_NEVER_EXEC).replace("@EXEC_SECTION@\n", section)


def ops_overlay(ns, co, kube, aws, env_dir, guard_cmd, ops_paths, ex=None, wrapper=None):
    """The ops settings: the company settings with the ops overlay."""
    o = json.loads(json.dumps(ns))
    pm = o.setdefault("permissions", {})
    wall_exec_deny = exec_rules(env_dir, co, ex, wrapper)[0] if ex else []
    deny = [x for x in pm.get("deny") or []
            if not (kube and x.startswith("Bash(kubectl")) and not (aws and x.startswith("Bash(aws"))
            and x not in wall_exec_deny]
    ed = tilde(os.path.join(env_dir, co))
    keep = {kube["kubeconfig"]} if kube else set()
    if aws:
        keep.add(aws["config"])
    names = sorted(os.listdir(os.path.join(env_dir, co))) if os.path.isdir(os.path.join(env_dir, co)) else []
    cred = [f"Read({ed}/{n})" for n in names if n not in keep] + [f"Edit({ed}/**)", "Read(~/.aws/**)", "Edit(~/.aws/**)",
                                                                  "Read(~/.kube/**)", "Edit(~/.kube/**)"]
    pm["deny"] = addu(deny, OPS_DENY + cred + [f"Edit({tilde(p)})" for p in ops_paths])
    pm["allow"] = (OPS_ALLOW_KUBE if kube else []) + (OPS_ALLOW_AWS if aws else [])
    pm["defaultMode"] = "acceptEdits"
    sb = o.setdefault("sandbox", {})
    fs = sb.setdefault("filesystem", {})
    if ex:
        _, _, ask_, excl, kdeny = exec_rules(env_dir, co, ex, wrapper)
        pm["deny"] = addu(pm["deny"], kdeny + [f"Edit({tilde(OPS_AUDIT_DIR)}/**)"])
        pm["ask"] = addu(pm.get("ask"), ask_)
        sb["excludedCommands"] = addu(sb.get("excludedCommands"), excl)
        fs["denyWrite"] = addu(fs.get("denyWrite"), [tilde(OPS_AUDIT_DIR)])
    fs["allowRead"] = [x for x in fs.get("allowRead") or [] if not (x == ed or x.startswith(ed + "/"))] \
        + [f"{ed}/{n}" for n in sorted(keep)]
    fs["denyRead"] = addu(fs.get("denyRead"), [ed, "~/.aws", "~/.kube"])
    fs["denyWrite"] = addu(fs.get("denyWrite"), [tilde(p) for p in ops_paths])
    net = sb.setdefault("network", {})
    hosts = (kube or {}).get("api_hosts", []) + (aws or {}).get("hosts", [])
    if hosts:
        net["allowedDomains"] = addu(net.get("allowedDomains"), hosts)
    pre = o.setdefault("hooks", {}).setdefault("PreToolUse", [])
    if not any("ops-guard.py" in json.dumps(h) for h in pre):
        pre.append({"matcher": "Bash", "hooks": [{"type": "command", "command": guard_cmd, "timeout": 15, "onFailure": "block"}]})
    return o


GUARD_DENY = ["Bash(rm -rf*)", "Bash(rm -fr*)", "Bash(rm -Rf*)", "Bash(rm -fR*)", "Bash(rm -r -f*)", "Bash(rm -f -r*)",
              "Bash(rm -R -f*)", "Bash(rm -f -R*)", "Bash(rm --recursive --force*)", "Bash(rm --force --recursive*)",
              "Bash(rm -r --force*)", "Bash(rm --recursive -f*)", "Bash(git reset --hard*)"]
ALLOW_TOOLS = ("Read", "Glob", "Grep")
ALLOW_REFUSED = ("rm", "sudo", "su", "aws", "gcloud", "az", "kubectl", "helm", "tofu", "terraform", "ssh", "scp",
                 "sftp", "rsync", "curl", "wget", "nc", "eval", "exec", "bash", "sh", "zsh", "env", "xargs",
                 "chmod", "chown", "ln", "dd", "security", "launchctl", "osascript", "op", "git push", "git reset",
                 "git clean", "git config", "git remote add", "git remote set-url", "gh pr merge", "glab mr merge",
                 "gh auth", "glab auth", "gh secret", "glab variable", "gh release", "docker run", "docker exec")


def allow_problem(rule):
    """None when a repository allow rule may move into the company settings, else why not."""
    import re
    if rule in ALLOW_TOOLS:
        return None
    if re.fullmatch(r"mcp__[A-Za-z0-9_-]+__[A-Za-z0-9_-]+", rule):
        return None
    m = re.fullmatch(r"Bash\((.+)\)", rule, re.S)
    if not m:
        return "only Bash(...), mcp__<server>__<tool> and bare Read/Glob/Grep move to the company settings"
    cmd = m.group(1).strip()
    if any(t in cmd for t in (";", "&", "|", "`", "$(", ">", "<", "\n")):
        return "shell operators in an allow rule"
    word = re.sub(r"(:\*|\*)$", "", cmd).strip()
    if not word or not re.match(r"[A-Za-z0-9._/-]", word) or word.startswith(("*", "-")):
        return "the rule has no fixed command word"
    words = word.split()
    for bad in ALLOW_REFUSED:
        b = bad.split()
        if words[:len(b)] == b or (len(words) < len(b) and b[:len(words)] == words and cmd.endswith("*")):
            return f"'{bad}' commands are never pre-approved"
    return None


def allow_cmd(rule):
    """The command text of a Bash(...) rule with its trailing wildcard removed."""
    return rule[5:-1].strip().removesuffix(":*").removesuffix("*").strip() if rule.startswith("Bash(") else None


def shadowed_by(rule, others):
    """The first deny/ask rule that wins over a Bash allow rule (prefix overlap), or None."""
    c = allow_cmd(rule)
    if c is None:
        return None
    for o in others:
        oc = allow_cmd(o)
        if oc and (c.startswith(oc) or oc.startswith(c)):
            return o
    return None


def read_scopes(co, roots):
    """Folders a bare Read/Glob/Grep allow is narrowed to: the company's roots, minus nested companies."""
    out, left = [], []
    for r in roots[co]:
        nested = [x for o, rs in roots.items() if o != co for x in rs if inside(x, r) and x != r]
        if not nested:
            out.append(r)
            continue
        for n in sorted(os.listdir(r)) if os.path.isdir(r) else []:
            p = os.path.join(r, n)
            if n.startswith(".") or not os.path.isdir(p) or os.path.islink(p):
                continue
            if any(inside(x, p) or inside(p, x) for x in nested):
                left.append(p)
                continue
            out.append(p)
    return out, left


def pnpm_lock_paths(uid, tmp=None):
    return [f"{t}/{n}-{uid}" for n in PNPM_LOCK_DIRS for t in ((tmp,) if tmp else ("/tmp", "/private/tmp"))]


def helper_path(bin_root, co, name="orca-session"):
    return os.path.join(bin_root, co, name)


CRISOL_TOOLS = ("crisol-sync", "branch-upstream")


def crisol_rules(bin_root, co, templates):
    """(excludedCommands, ask, denyWrite, Edit deny) for a company's crisol-sync and branch-upstream."""
    ex, ask = [], []
    for n in CRISOL_TOOLS:
        h = helper_path(bin_root, co, n)
        ex += [h, h + " *"]
        ask += [f"Bash({h}*)", f"Bash({n}*)"]
    return ex, ask, [tilde(bin_root), tilde(templates)], [f"Edit({tilde(bin_root)}/**)", f"Edit({tilde(templates)}/**)"]


def orca_rules(bin_root, co):
    """(excludedCommands, ask, denyWrite, Edit deny) for a company's orca-session."""
    h = helper_path(bin_root, co)
    return [h, h + " *"], [f"Bash({h}*)", "Bash(orca-session*)"], [tilde(bin_root)], [f"Edit({tilde(bin_root)}/**)"]


def status_rules(bin_root, co):
    """(excludedCommands, ask, denyWrite, Edit deny) for a company's orca-status (round 19)."""
    h = helper_path(bin_root, co, "orca-status")
    return [h, h + " *"], [f"Bash({h}*)", "Bash(orca-status*)"], [tilde(bin_root)], [f"Edit({tilde(bin_root)}/**)"]


CRYPTOSPACE = "cryptospace"
CORE_PYTEST = "core-pytest"
COOKIECUTTER_ENV_DENY = [f"{t}(**/.envs/**)" for t in ("Read", "Edit")]
DOCKER_BIN_DEFAULT = "/usr/local/bin/docker"
GIT_BIN_DEFAULT = "/usr/bin/git"


def core_pytest_rules(bin_root, co):
    """(excludedCommands, ask, denyWrite, Edit deny, env deny) for Cryptospace core-pytest."""
    h = helper_path(bin_root, co, CORE_PYTEST)
    return ([h, h + " *"], [f"Bash({h}*)", f"Bash({CORE_PYTEST}*)"],
            [tilde(bin_root)], [f"Edit({tilde(bin_root)}/**)"], COOKIECUTTER_ENV_DENY)


CORE_JUST = "core-just"
COOKIECUTTER_ENV_DENY_ABS = [f"{t}({p}.envs/**)" for t in ("Read", "Edit") for p in ("**/", "//**/")]
CORE_NETWORK_DEFAULT = "core_cardholder_network"
CORE_POSTGRES_DEFAULT = "cardholder_local_postgres"


def core_just_rules(bin_root, co):
    """(excludedCommands, ask, denyWrite, Edit deny, env deny) for Cryptospace core-just (round 16)."""
    h = helper_path(bin_root, co, CORE_JUST)
    return ([h, h + " *"], [f"Bash({h}*)", f"Bash({CORE_JUST}*)"],
            [tilde(bin_root)], [f"Edit({tilde(bin_root)}/**)"], COOKIECUTTER_ENV_DENY_ABS)
HOSTS = {"github.com": ("GH_TOKEN", "x-access-token", "gh-token"),
         "gitlab.com": ("GITLAB_TOKEN", "oauth2", "gitlab-token"),
         "bitbucket.org": ("BITBUCKET_TOKEN", "x-bitbucket-api-token-auth", "bitbucket-token")}


def ssh_org(url):
    """(host, org) of an SSH remote, else None."""
    import re
    m = re.match(r"^(?:ssh://)?git@([^:/]+)(?::\d+)?[:/]([^/]+)/", url)
    return (m.group(1), m.group(2)) if m else None


def mirror(rule):
    """Edit rule for a committed Write(path) deny, or None (state.json rules are left alone)."""
    if not (rule.startswith("Write(") and rule.endswith(")")) or "state.json" in rule:
        return None
    p = rule[6:-1]
    if p.startswith("//") or p.startswith("~/") or p.startswith("**/"):
        return f"Edit({p})"
    p = p[2:] if p.startswith("./") else p.lstrip("/")
    return f"Edit(**/{p})"


def env_wild(rule):
    """True for an Edit/Write/Read rule on every .env.<x> file (.env.* or .env*)."""
    import re
    return bool(re.fullmatch(r"(Edit|Write|Read)\((?:\./|\*\*/|//\*\*/|/)?\.env(\.\*|\*)\)", rule))


def public_env_deny(rule):
    """True if a wildcard deny would match a template file or Expo's public env files.
    Exact per-path rules (//.../.env.production from --env-reads) are left alone."""
    import re
    m = re.fullmatch(r"(?:Read|Edit|Write)\((.+)\)$", rule)
    if not m:
        return False
    pat = m.group(1)
    if "*" not in pat:
        return False
    base = pat.rsplit("/", 1)[-1]
    return base in PUBLIC_ENV_NAMES or base.endswith(TEMPLATE_SUFFIXES)


BROAD_PLANT = (
    "Edit(//**/.claude/settings*.json)", "Edit(**/.claude/settings*.json)",
    "Edit(//**/.envrc)", "Edit(**/.envrc)",
    "Read(//**/.claude/settings*.json)", "Read(**/.claude/settings*.json)",
)
INSTALL_DIR_NAMES = {"node_modules", ".pnpm", ".pnpm-store", "pnpm-store"}


def in_pkg_tree(p, home=None):
    """True for node_modules, the pnpm store, or system tmp (package extracts).
    A HOME that itself lives under /tmp (tests) is not treated as tmp."""
    parts = p.replace("\\", "/").split("/")
    if any(x in INSTALL_DIR_NAMES for x in parts):
        return True
    n = p.replace("\\", "/")
    if "/Library/pnpm/" in n or "/Caches/pnpm/" in n or "/share/pnpm/" in n:
        return True
    if home is None:
        home = os.path.expanduser("~")
    roots = {home.rstrip("/")}
    try:
        roots.add(os.path.realpath(home).rstrip("/"))
    except OSError:
        pass

    def under(path, root):
        path, root = path.rstrip("/"), root.rstrip("/")
        return path == root or path.startswith(root + "/")

    if any(under(n, tmp) for tmp in ("/tmp", "/private/tmp", "/var/tmp", "/private/var/tmp")):
        if not any(under(n, h) for h in roots):
            return True
    return False


def plant_dirs(root, depth=3):
    out = [root]
    if not os.path.isdir(root) or in_pkg_tree(root):
        return out

    def walk(cur, d):
        if d <= 0:
            return
        try:
            names = sorted(os.listdir(cur))
        except OSError:
            return
        for n in names:
            if n in INSTALL_DIR_NAMES or n in PRUNE:
                continue
            p = os.path.join(cur, n)
            if not os.path.isdir(p) or os.path.islink(p) or in_pkg_tree(p):
                continue
            out.append(p)
            walk(p, d - 1)

    walk(root, depth)
    return out


def scoped_plant_denies(root_list):
    """Edit(.claude/settings*.json) and Edit(.envrc) at these folders, never under package trees."""
    seen, rules = set(), []
    for r in root_list:
        for d in plant_dirs(r):
            if in_pkg_tree(d):
                continue
            td = tilde(d)
            for suf in (".claude/settings*.json", ".envrc"):
                rule = f"Edit({td}/{suf})"
                if rule not in seen:
                    seen.add(rule)
                    rules.append(rule)
    return rules


def is_broad_plant(rule):
    import re
    return bool(re.fullmatch(r"(?:Read|Edit|Write)\((?://\*\*/|\*\*/)(?:\.claude/settings\*\.json|\.envrc)\)", rule))


def secret_static(name):
    import fnmatch
    return any(fnmatch.fnmatchcase(name, n) for n in SECRET_FILES)


def secret_candidate(name):
    """an untracked file with this name is treated as a secret (beyond SECRET_FILES)."""
    if name.endswith(TEMPLATE_SUFFIXES) or secret_static(name):
        return False
    return name.startswith(".env.") or name.startswith(".dev.vars.") or name in ("local.yaml", "local.yml")


def secret_scan(top, skip, depth=4):
    """(untracked secret candidates, tracked files that match SECRET_FILES) in one checkout."""
    found = []
    base = top.rstrip("/").count("/")
    for d, subs, files in os.walk(top):
        if any(inside(d, x) for x in skip):
            subs[:] = []
            continue
        subs[:] = [x for x in subs if x not in PRUNE and x != ".git" and not os.path.islink(os.path.join(d, x))
                   and not os.path.exists(os.path.join(d, x, ".git")) and d.count("/") - base < depth]
        found += [os.path.join(d, f) for f in files
                  if (secret_static(f) or secret_candidate(f)) and not os.path.islink(os.path.join(d, f))]
    if not found:
        return [], []
    try:
        tr = subprocess.run(["git", "-C", top, "ls-files", "-z", "--"] + [os.path.relpath(f, top) for f in found],
                            capture_output=True, text=True, timeout=20,
                            env={k: v for k, v in os.environ.items() if not k.startswith("GIT_")}).stdout
    except (OSError, subprocess.SubprocessError):
        tr = ""
    tracked = {os.path.join(top, x) for x in tr.split("\0") if x}
    cand = sorted(f for f in found if f not in tracked and secret_candidate(os.path.basename(f)))
    bad = sorted(f for f in found if f in tracked and secret_static(os.path.basename(f)))
    return cand, bad


def husky_rule(p, pattern=False):
    return f"Edit(//{p.lstrip('/')}{'/*' if pattern else ''}/.husky/**)"


def checkouts(g):
    """(main checkout, [linked worktree folders that exist]) of a .git folder."""
    out, wt = [], os.path.join(g, "worktrees")
    if os.path.isdir(wt):
        for w in sorted(os.listdir(wt)):
            try:
                t = open(os.path.join(wt, w, "gitdir")).read().strip()
            except OSError:
                continue
            d = os.path.realpath(os.path.dirname(t if os.path.isabs(t) else os.path.join(wt, w, t)))
            if os.path.isdir(d):
                out.append(d)
    return os.path.dirname(g), out


def unwrite(deny):
    """Write(...) path denies replaced by Edit(...) (Write rules never match; Edit covers Write).
    Drops a converted rule when that Edit(...) is already present. Returns (new, converted).
    https://code.claude.com/docs/en/permissions/"""
    out, conv = [], []
    for x in deny or []:
        if x.startswith("Write(") and x.endswith(")"):
            e = "Edit(" + x[6:]
            conv.append(x)
            if e not in out:
                out.append(e)
        elif x not in out:
            out.append(x)
    return out, conv


def say(*a):
    print(*a, flush=True)


def die(msg):
    sys.stderr.write(f"STOP: {msg}\n")
    sys.exit(1)


def exp(p):
    return os.path.expanduser(p)


def tilde(p):
    for h in (HOME, HOME_REAL):
        if p.startswith(h + "/"):
            return "~/" + p[len(h) + 1:]
    return p


def real_loose(p):
    """realpath of the deepest existing ancestor, plus the rest (the target may not exist)."""
    p, rest = os.path.abspath(p), []
    while not os.path.exists(p) and os.path.dirname(p) != p:
        p, tail = os.path.dirname(p), os.path.basename(p)
        rest.insert(0, tail)
    return os.path.join(os.path.realpath(p), *rest)


def inside(p, root, fold=False):
    a, b = (p.lower(), root.lower()) if fold else (p, root)
    return a == b or a.startswith(b.rstrip("/") + "/")


def git_cfg(f, *keys):
    """values of keys in one config FILE only (no includes, no env)."""
    if not os.path.isfile(f):
        return []
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env["GIT_CONFIG_NOSYSTEM"] = "1"
    out = []
    for k in keys:
        r = subprocess.run(["git", "config", "--file", f, "--get-regexp", k], capture_output=True, text=True, env=env)
        out += [(l.partition(" ")[0], l.partition(" ")[2].strip()) for l in r.stdout.splitlines() if l.strip()]
    return out


def load(p):
    with open(p) as f:
        return json.load(f)


def dump(o):
    return json.dumps(o, indent=2, ensure_ascii=False) + "\n"


def addu(lst, items):
    lst = list(lst or [])
    for i in items:
        if i not in lst:
            lst.append(i)
    return lst


def no_merge(lst):
    return [x for x in (lst or []) if not (x.startswith("Bash(glab mr merge") or x.startswith("Bash(gh pr merge"))]


class Plan:
    def __init__(self, apply, ts):
        self.apply, self.ts, self.changes, self.manifest = apply, ts, [], {}

    def stage(self, target, new_text, mode=0o644, old_obj=None, new_obj=None):
        old_text = open(target).read() if os.path.isfile(target) else None
        same = (old_obj == new_obj) if old_obj is not None and new_obj is not None else (old_text == new_text)
        if same:
            say(f"= {tilde(target)} (unchanged)")
            return
        self.changes.append(target)
        if old_text is None:
            say(f"+ {tilde(target)} ({new_text.count(chr(10))} lines, new)")
        else:
            say(f"~ {tilde(target)}")
            a = dump(old_obj) if old_obj is not None else old_text
            for l in list(difflib.unified_diff(a.splitlines(), new_text.splitlines(), lineterm="", n=1))[2:]:
                say("    " + l)
        if self.apply:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            b = f"{target}.{SUF}-{self.ts}"
            if old_text is not None:
                shutil.copy2(target, b)
                os.chmod(b, 0o600)
                self.manifest[target] = b
            else:
                self.manifest[target] = None
            tmp = target + ".sessfix-tmp"
            with open(tmp, "w") as f:
                f.write(new_text)
            os.chmod(tmp, mode if old_text is None else (os.stat(target).st_mode & 0o777))
            os.replace(tmp, target)


def find_git_dirs(roots, skip):
    """main repositories (.git folders) under roots, depth <= 6, skipping nested companies."""
    found = []
    for r in roots:
        if not os.path.isdir(r):
            continue
        base = r.rstrip("/").count("/")
        for d, subs, _ in os.walk(r):
            if any(inside(d, s) for s in skip):
                subs[:] = []
                continue
            keep = []
            for s in sorted(subs):
                p = os.path.join(d, s)
                if s == ".git":
                    if p.count("/") - base <= 6 and not any(inside(p, x) for x in skip):
                        found.append(p)
                elif s not in PRUNE and not os.path.islink(p) and p.count("/") - base < 6:
                    keep.append(s)
            subs[:] = keep
    out = []
    for g in found:
        if g not in out:
            out.append(g)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", nargs="?", default="plan", choices=["plan", "rollback"])
    ap.add_argument("ts", nargs="?")
    ap.add_argument("--company", action="append", help="limit to these companies (default: all in the map)")
    ap.add_argument("--ci-policy", help="JSON {company: {no_prompt_repos: [...], prompt_repos: [...]}}")
    ap.add_argument("--map", default=os.path.join(HOME, ".claude/company-map.json"))
    ap.add_argument("--user-settings", default=os.path.join(HOME, ".claude/settings.json"))
    ap.add_argument("--launcher", default=os.path.join(HOME, ".claude/company-launch.zsh"))
    ap.add_argument("--hooks-dir", default=os.path.join(HOME, ".claude/hooks"))
    ap.add_argument("--gitconfig-dir", default=os.path.join(HOME, ".config/git/company"))
    ap.add_argument("--manifest-dir", default=os.path.join(HOME, ".claude/session-fixes"))
    ap.add_argument("--preamble-hook", default=os.path.join(HOME, ".claude/hooks/memory-preamble.sh"))
    ap.add_argument("--https-orgs", help='JSON {"<co>": {"github.com": ["Org", ...]}}')
    ap.add_argument("--env-dir", default=os.path.join(HOME, ".company-env"))
    ap.add_argument("--gh-dir-root", default=os.path.join(HOME, ".cache/gh-company"))
    ap.add_argument("--company-bin", help="folder with <co>/<tool> files to install for each company")
    ap.add_argument("--bin-root", default=os.path.join(HOME, ".claude/company-bin"))
    ap.add_argument("--envrc-exports", help='JSON {"<co>": [["VAR", "file in ~/.company-env/<co>"], ...]}')
    ap.add_argument("--orca-runtime-read", action="store_true", help="let company sessions read the Orca runtime file")
    ap.add_argument("--orca-file", default=ORCA_FILE)
    ap.add_argument("--orca-helper", action="store_true", help="install orca-session for every company")
    ap.add_argument("--orca-status", action="store_true",
                    help="install the read-only orca-status helper for every company (round 19)")
    ap.add_argument("--ps-bin", default="/bin/ps", help="absolute ps binary baked into orca-status")
    ap.add_argument("--gh-actions-logs", action="store_true", help="allow the GitHub Actions log host where github.com is allowed")
    ap.add_argument("--worktree-git", action="store_true",
                    help="session git defaults for branches without upstream; config.worktree deny only with extensions.worktreeConfig")
    ap.add_argument("--husky-scope", action="store_true", help=".husky deny on repository roots only (not node_modules)")
    ap.add_argument("--env-templates", action="store_true", help="explicit secret env denies; .env.example and templates editable")
    ap.add_argument("--nested-envrc", action="store_true", help="add the isolation exports to .envrc files that shadow the company one")
    ap.add_argument("--env-reads", action="store_true", help="secret-file Read/Edit denies in every company (repo .env.* rules can go)")
    ap.add_argument("--pnpm-locks", action="store_true", help="allow writes to pnpm's /tmp lock folders only")
    ap.add_argument("--pnpm-uid", type=int, default=os.getuid(), help=argparse.SUPPRESS)
    ap.add_argument("--pnpm-tmp", help=argparse.SUPPRESS)   # tests: one temp folder instead of /tmp and /private/tmp
    ap.add_argument("--watchman-off", action="store_true", help="watchman stub on the session PATH (jest/metro crawl without it)")
    ap.add_argument("--crisol-artifacts", action="store_true", help="Edit allow for Crisol's docs/ai artifact folders")
    ap.add_argument("--scope-guard-globs", action="store_true",
                    help="replace //**/.claude/settings*.json and //**/.envrc with per-folder rules")
    ap.add_argument("--golangci-cache", action="store_true",
                    help="company-scoped GOLANGCI_LINT_CACHE on allowWrite")
    ap.add_argument("--ops-role", action="store_true", help="ops-claude per company in --ops-config (round 15)")
    ap.add_argument("--ops-config", help='JSON {"<co>": {"kube": {...}, "aws": {...}}}: read-only pointers only')
    ap.add_argument("--kubectl-bin", default=shutil.which("kubectl") or "/opt/homebrew/bin/kubectl")
    ap.add_argument("--direnv-bin", default=shutil.which("direnv") or "")
    ap.add_argument("--guard-denies", action="store_true", help="company Bash denies for rm -rf (all forms) and git reset --hard")
    ap.add_argument("--guard-skip", action="append", default=[], help="company left out of --guard-denies (repeatable)")
    ap.add_argument("--company-allows", help='JSON {"<co>": {"<repo>": ["Bash(...)", ...]}}: repo allow lists moved to the company')
    ap.add_argument("--crisol-helpers", action="store_true", help="install crisol-sync and branch-upstream for every company")
    ap.add_argument("--crisol-templates", default=os.path.join(HOME, ".claude/skills/crisol-bootstrap/templates"))
    ap.add_argument("--git-bin", default="/usr/bin/git")
    ap.add_argument("--orca-cli", default=ORCA_CLI)
    ap.add_argument("--helper-python", default="/usr/bin/python3")
    ap.add_argument("--cryptospace-core-pytest", action="store_true",
                    help="install core-pytest for Cryptospace only (compose pytest; no docker socket allow)")
    ap.add_argument("--docker-bin", default=DOCKER_BIN_DEFAULT,
                    help="absolute docker binary baked into core-pytest (default /usr/local/bin/docker)")
    ap.add_argument("--cryptospace-core-just", action="store_true",
                    help="install core-just for Cryptospace only (manage check, makemigrations --check, schema-v4, "
                         "schema-v4-check, pytest, Crisol capture; reuses the running core stack)")
    ap.add_argument("--core-network", default=CORE_NETWORK_DEFAULT,
                    help="external docker network of the running core stack (default core_cardholder_network)")
    ap.add_argument("--core-postgres", default=CORE_POSTGRES_DEFAULT,
                    help="postgres container that must be running (default cardholder_local_postgres)")
    for part in ("merge-deny", "ci-hook", "git-write", "git-include", "gh-dir", "edit-deny", "preamble-gate"):
        ap.add_argument(f"--no-{part}", action="store_true")
    a = ap.parse_args()
    apply = os.environ.get("APPLY") == "1"

    if a.cmd == "rollback":
        if not a.ts:
            die("usage: session-fixes.py rollback <ts>")
        mf = os.path.join(a.manifest_dir, f"{a.ts}.json")
        if not os.path.isfile(mf):
            die(f"no manifest {tilde(mf)}")
        for t, b in load(mf).items():
            if b:
                say(f"< restore {tilde(t)}")
                if apply:
                    shutil.copy2(b, t)
                    os.remove(b)
                    if os.path.basename(t) == ".envrc" and shutil.which("direnv"):
                        subprocess.run(["direnv", "allow", t], capture_output=True)
            else:
                say(f"- remove {tilde(t)} (new file)")
                if apply and os.path.exists(t):
                    os.remove(t)
        if apply:
            os.remove(mf)
            say("rolled back; restart the companies' Claude sessions")
        else:
            say("dry run; add APPLY=1")
        return

    for t in ("git",):
        if not shutil.which(t):
            die(f"missing {t}")
    for f in (a.map, a.user_settings):
        if not os.path.isfile(f):
            die(f"missing {f}")
    here = os.path.dirname(os.path.abspath(__file__))
    hook = next((p for p in (os.path.join(here, "ci-guard.py"), os.path.join(here, "..", "lib", "ci-guard.py"))
                 if os.path.isfile(p)), None)
    if not a.no_ci_hook and not hook:
        die("ci-guard.py not found next to this script or in ../lib")
    helper_src = None
    if a.orca_helper:
        here = os.path.dirname(os.path.abspath(__file__))
        helper_src = next((p for p in (os.path.join(here, "orca-session.in"), os.path.join(here, "..", "lib", "orca-session.in"))
                           if os.path.isfile(p)), None) or die("orca-session.in not found next to this script or in ../lib")
        if not (os.path.isabs(a.helper_python) and os.access(a.helper_python, os.X_OK)):
            die(f"--helper-python {a.helper_python} is not an executable absolute path")
        if not os.path.isabs(a.orca_cli):
            die("--orca-cli must be an absolute path")
    status_src = None
    if a.orca_status:
        here = os.path.dirname(os.path.abspath(__file__))
        status_src = next((p for p in (os.path.join(here, "orca-status.in"), os.path.join(here, "..", "lib", "orca-status.in"))
                           if os.path.isfile(p)), None) or die("orca-status.in not found next to this script or in ../lib")
        if not (os.path.isabs(a.helper_python) and os.access(a.helper_python, os.X_OK)):
            die(f"--helper-python {a.helper_python} is not an executable absolute path")
        for k, v in (("--orca-cli", a.orca_cli), ("--ps-bin", a.ps_bin)):
            if not os.path.isabs(v):
                die(f"{k} must be an absolute path")
    crisol_src = {}
    if a.crisol_helpers:
        here = os.path.dirname(os.path.abspath(__file__))
        for n in CRISOL_TOOLS:
            crisol_src[n] = next((p for p in (os.path.join(here, n + ".in"), os.path.join(here, "..", "lib", n + ".in"))
                                  if os.path.isfile(p)), None) or die(f"{n}.in not found next to this script or in ../lib")
        if not (os.path.isabs(a.helper_python) and os.access(a.helper_python, os.X_OK)):
            die(f"--helper-python {a.helper_python} is not an executable absolute path")
        if not os.path.isabs(a.git_bin):
            die("--git-bin must be an absolute path")
        a.crisol_templates = os.path.abspath(exp(a.crisol_templates))
    core_pytest_src = None
    if a.cryptospace_core_pytest:
        here = os.path.dirname(os.path.abspath(__file__))
        core_pytest_src = next((p for p in (os.path.join(here, "core-pytest.in"),
                                            os.path.join(here, "..", "lib", "core-pytest.in"))
                                if os.path.isfile(p)), None) or die("core-pytest.in not found next to this script or in ../lib")
        if not (os.path.isabs(a.helper_python) and os.access(a.helper_python, os.X_OK)):
            die(f"--helper-python {a.helper_python} is not an executable absolute path")
        if not os.path.isabs(a.docker_bin):
            die("--docker-bin must be an absolute path")
        if not os.path.isabs(a.git_bin):
            die("--git-bin must be an absolute path")
    core_just_src = None
    if a.cryptospace_core_just:
        here = os.path.dirname(os.path.abspath(__file__))
        core_just_src = next((p for p in (os.path.join(here, "core-just.in"),
                                          os.path.join(here, "..", "lib", "core-just.in"))
                              if os.path.isfile(p)), None) or die("core-just.in not found next to this script or in ../lib")
        if not (os.path.isabs(a.helper_python) and os.access(a.helper_python, os.X_OK)):
            die(f"--helper-python {a.helper_python} is not an executable absolute path")
        for flag, v in (("--docker-bin", a.docker_bin), ("--git-bin", a.git_bin)):
            if not os.path.isabs(v):
                die(f"{flag} must be an absolute path")
        import re
        for flag, v in (("--core-network", a.core_network), ("--core-postgres", a.core_postgres)):
            if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,127}", v):
                die(f"{flag} must be a docker object name")
    cmap = load(a.map)
    comps = cmap.get("companies") or die("company map has no companies")
    sel = a.company or list(comps)
    for co in sel:
        if co not in comps:
            die(f"{co} is not in {tilde(a.map)}")
    policy = load(a.ci_policy) if a.ci_policy else {}
    for co, p in policy.items():
        if co not in comps:
            die(f"--ci-policy names {co}, which is not in the map")
        if set(p) - {"no_prompt_repos", "prompt_repos"} or not all(
                isinstance(v, list) and all(isinstance(x, str) and x for x in v) for v in p.values()):
            die(f"--ci-policy {co}: only no_prompt_repos/prompt_repos lists of globs")
        if "*" in p.get("no_prompt_repos", []):
            die(f"--ci-policy {co}: '*' in no_prompt_repos would skip the prompt everywhere")
    roots = {co: [os.path.realpath(exp(r)) for r in c.get("roots", [])] for co, c in comps.items()}
    ops = {}
    if a.ops_role:
        if not a.ops_config:
            die("--ops-role needs --ops-config")
        for co, cfg in load(a.ops_config).items():
            if co.startswith("_"):
                continue
            if co not in comps:
                die(f"--ops-config names {co}, which is not in the map")
            if any(":" in r for r in roots[co]):
                die(f"{co}: a folder with ':' cannot be pinned in ops-claude")
            ops[co] = ops_check(co, cfg, a.env_dir)
    for co in a.guard_skip:
        if co not in comps:
            die(f"--guard-skip names {co}, which is not in the map")
    allows = {}
    if a.company_allows:
        for co, repos in load(a.company_allows).items():
            if co.startswith("_"):
                continue
            if co not in comps:
                die(f"--company-allows names {co}, which is not in the map")
            if not isinstance(repos, dict) or not all(isinstance(v, list) and all(isinstance(x, str) for x in v)
                                                      for v in repos.values()):
                die(f"--company-allows {co}: a map of repository -> list of rules")
            for repo, rules in repos.items():
                for r in rules:
                    why = allow_problem(r)
                    if why:
                        die(f"--company-allows {co}/{repo}: {r}: {why}")
            allows[co] = repos
    ts = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    plan = Plan(apply, ts)
    warn = []
    say(f"== session fixes for {', '.join(sel)} ({'APPLY' if apply else 'dry run'})")

    # ---- per company inspection ------------------------------------------------------------
    say("[checks]")
    r = subprocess.run(["git", "--version"], capture_output=True, text=True).stdout.split()
    say(f"  git {r[2] if len(r) > 2 else '?'} (GIT_CONFIG_COUNT needs 2.31+)")
    us = load(a.user_settings)
    for co in sel:
        c = comps[co]
        sp = exp(c.get("settings", ""))
        if not os.path.isfile(sp):
            warn.append(f"{co}: settings file {tilde(sp)} missing; company skipped")
            continue
        s = load(sp)
        hosts = (s.get("sandbox", {}).get("network", {}) or {}).get("allowedDomains", []) or []
        gc = os.path.join(a.gitconfig_dir, f"{co}.gitconfig")
        sections = git_cfg(gc, r"^url\..*\.insteadof$", r"^credential\..*\.helper$")
        orgs = sorted({k.split(".", 1)[1].rsplit(".", 1)[0] for k, v in sections if k.startswith("credential.") and v})
        if not os.path.isfile(gc):
            warn.append(f"{co}: no company gitconfig {tilde(gc)}; sessions get no per-session git config")
        elif not orgs:
            warn.append(f"{co}: {tilde(gc)} has no credential helper for any org (no token configured); include is a no-op")
        allp = (us.get("permissions", {}).get("deny", []) or []) + (s.get("permissions", {}).get("deny", []) or [])
        aws = any(x.startswith("Bash(aws") for x in allp)
        say(f"  {co}: git hosts {[h for h in hosts if h in ('gitlab.com', 'github.com', 'bitbucket.org')]}; "
            f"gitconfig helpers for {orgs or 'none'}; Bash(aws*) deny {'yes' if aws else 'NO'}; "
            f"ci_jobs {'set' if c.get('ci_jobs') else 'none (ci-guard asks)'}")

    # ---- user baseline ---------------------------------------------------------------------
    say("")
    say("== changes")
    if True:
        nu = json.loads(json.dumps(us))
        perms = nu.setdefault("permissions", {})
        if not a.no_edit_deny:
            perms["deny"], conv = unwrite(perms.get("deny"))
            for x in conv:
                fixes_report.append(f"  user: {x} -> Edit({x[6:]}")
        if a.husky_scope and HUSKY_ALL in (perms.get("deny") or []):
            perms["deny"] = [x for x in perms["deny"] if x != HUSKY_ALL]
            husky_report.append(f"  user: removed {HUSKY_ALL} (it also matched node_modules/**/.husky)")
        if a.scope_guard_globs:
            old_d = perms.get("deny") or []
            dropped = [x for x in old_d if is_broad_plant(x)]
            root_list = []
            for co, rs in roots.items():
                skip = [r2 for o, r3 in roots.items() if o != co for r2 in r3 if any(inside(r2, x) and r2 != x for x in rs)]
                root_list += list(rs)
                if all(os.path.isdir(r) for r in rs) or any(os.path.isdir(r) for r in rs):
                    for g in find_git_dirs(rs, skip):
                        top, wts = checkouts(g)
                        root_list += [top] + wts
            added = scoped_plant_denies(root_list)
            perms["deny"] = addu([x for x in old_d if x not in dropped], added)
            plant_report.append(f"  user: removed {len(dropped)} broad settings/.envrc glob(s), added {len(added)} per-folder rule(s)")
        if a.pnpm_locks:
            ufs = nu.setdefault("sandbox", {}).setdefault("filesystem", {})
            ufs["allowWrite"] = addu(ufs.get("allowWrite"), pnpm_lock_paths(a.pnpm_uid, a.pnpm_tmp))
            for x in ufs.get("denyWrite") or []:
                if exp(x).rstrip("/") in ("/tmp", "/private/tmp"):
                    warn.append(f"user denyWrite {x} covers the pnpm lock folders; denyWrite wins")
        if not a.no_merge_deny:
            perms["deny"] = addu(perms.get("deny"), MERGE_DENY)
            if "allow" in perms:
                perms["allow"] = no_merge(perms["allow"])
        if not a.no_ci_hook:
            pre = nu.setdefault("hooks", {}).setdefault("PreToolUse", [])
            if not any("ci-guard.py" in json.dumps(h) for h in pre):
                py = shutil.which("python3") or sys.executable
                cmd = f'"{py}" "{tilde(a.hooks_dir).replace("~", "$HOME", 1)}/ci-guard.py" "{tilde(a.map).replace("~", "$HOME", 1)}"'
                pre.append({"matcher": "Bash", "hooks": [{"type": "command", "command": cmd, "timeout": 15, "onFailure": "block"}]})
        plan.stage(a.user_settings, dump(nu), old_obj=us, new_obj=nu)
    if not a.no_ci_hook:
        plan.stage(os.path.join(a.hooks_dir, "ci-guard.py"), open(hook).read(), 0o755)
        nm = json.loads(json.dumps(cmap))
        for co in sel:
            if co in policy and not comps[co].get("ci_jobs"):
                nm["companies"][co]["ci_jobs"] = {"no_prompt_repos": policy[co].get("no_prompt_repos", []),
                                                  "prompt_repos": policy[co].get("prompt_repos", [])}
            elif co in policy:
                say(f"  {co}: ci_jobs already set, kept as is")
        plan.stage(a.map, dump(nm), old_obj=cmap, new_obj=nm)

    # ---- company settings ------------------------------------------------------------------
    repo_report = []
    for co in sel:
        sp = exp(comps[co].get("settings", ""))
        if not os.path.isfile(sp):
            continue
        s = load(sp)
        ns = json.loads(json.dumps(s))
        if not a.no_edit_deny:
            pm = ns.setdefault("permissions", {})
            pm["deny"], conv = unwrite(pm.get("deny"))
            for x in conv:
                fixes_report.append(f"  {co}: {x} -> Edit({x[6:]}")
            pm["deny"] = addu(pm["deny"], GIT_EDIT_DENY)
            skip0 = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
            mirrored = []
            company_files = {os.path.realpath(exp(c2.get("settings", ""))) for c2 in comps.values()}
            for f in repo_settings_files(roots[co], skip0):
                if os.path.realpath(f) in company_files:
                    continue
                try:
                    d0 = load(f).get("permissions", {}).get("deny", []) or []
                except (ValueError, OSError):
                    continue
                for x in d0:
                    m = mirror(x)
                    if m and m not in mirrored:
                        mirrored.append(m)
                        mirror_report.append(f"  {co}: {x} (in {tilde(f)}) -> {m}")
            pm["deny"] = addu(pm["deny"], mirrored)
            if a.env_templates:
                wild = [x for x in pm["deny"] if env_wild(x) or public_env_deny(x)]
                pm["deny"] = addu([x for x in pm["deny"] if not env_wild(x) and not public_env_deny(x)], ENV_DENY)
                for x in wild:
                    env_report.append(f"  {co}: {x} -> explicit secret env files (templates stay editable)")
        if not a.no_merge_deny and "allow" in ns.get("permissions", {}):
            ns["permissions"]["allow"] = no_merge(ns["permissions"]["allow"])
        if not a.no_git_write:
            skip = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
            gds = find_git_dirs(roots[co], skip)
            aw, dw, drop = [], [], set()
            for g in gds:
                tg = tilde(g)
                aw.append(tg)
                dw += [f"{tg}/hooks", f"{tg}/config", f"{tg}/config.worktree", f"{tg}/modules"]
                cfgs = [os.path.join(g, "config"), os.path.join(g, "config.worktree")]
                wtc = any(v.lower() in ("true", "yes", "on", "1") for _, v in git_cfg(cfgs[0], r"^extensions\.worktreeconfig$"))
                wt = os.path.join(g, "worktrees")
                live = [w for w in sorted(os.listdir(wt)) if os.path.isdir(os.path.join(wt, w))] if os.path.isdir(wt) else []
                for w in live:
                    if wtc or not a.worktree_git:
                        dw.append(f"{tg}/worktrees/{w}/config.worktree")
                    cfgs.append(os.path.join(wt, w, "config.worktree"))
                if a.worktree_git:
                    pre = f"{tg}/worktrees/"
                    for x in (ns.get("sandbox", {}).get("filesystem", {}).get("denyWrite") or []):
                        n = x[len(pre):-len("/config.worktree")] if x.startswith(pre) and x.endswith("/config.worktree") else None
                        if n and "/" not in n and (not wtc or n not in live):
                            drop.add(x)
                    wt_report.append((co, tilde(os.path.dirname(g)), wtc, len(live)))
                for f in cfgs:
                    for k, v in git_cfg(f, r"^core\.hookspath$", r"^include\.path$", r"^includeif\..*\.path$"):
                        top = os.path.dirname(g)
                        what = f"{tilde(top)}: {k}={v} (in {os.path.relpath(f, g)})"
                        if not (v.startswith("/") or v.startswith("~")):
                            if k == "core.hookspath" and not v.rstrip("/").startswith(".husky"):
                                warn.append(f"{co}: {what}: relative path outside .husky; it is inside the repository")
                            continue
                        t = real_loose(os.path.normpath(exp(v)))
                        owners = [o for o, rs in roots.items() for r2 in rs if inside(t, r2, fold=True)]
                        if owners:
                            # deny the target (as written and in the company folder's own case)
                            canon = [t]
                            for o in owners:
                                for r2 in roots[o]:
                                    if inside(t, r2, fold=True):
                                        canon.append(r2 + t[len(r2):])
                            for o in set(owners) | {co}:
                                if o in sel:
                                    plan_extra.setdefault(o, [])
                                    plan_extra[o] += [tilde(x) for x in canon]
                            warn.append(f"{co}: {what}: points inside {'/'.join(sorted(set(owners)))}'s folder; "
                                        f"write denied for {', '.join(sorted({tilde(x) for x in canon}))}"
                                        f"{'' if os.path.exists(t) else ' (target does not exist)'}")
                        else:
                            warn.append(f"{co}: {what}: outside every company folder (not writable by sessions)")
            repo_report.append((co, len(gds)))
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            if drop:
                fs["denyWrite"] = [x for x in fs.get("denyWrite") or [] if x not in drop]
                wt_dropped.extend((co, x) for x in sorted(drop))
            if aw:
                fs["allowWrite"] = addu(fs.get("allowWrite"), aw)
                fs["denyWrite"] = addu(fs.get("denyWrite"), dw)
            pending[co] = (sp, s, ns)
        else:
            pending[co] = (sp, s, ns)
    for co, (sp, s, ns) in pending.items():
        extra = plan_extra.get(co)
        if extra:
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), extra)
            if not a.no_edit_deny:
                pm = ns.setdefault("permissions", {})
                pm["deny"] = addu(pm.get("deny"), [f"Edit({x}/**)" for x in extra])
        if a.scope_guard_globs:
            pm = ns.setdefault("permissions", {})
            old_d = pm.get("deny") or []
            dropped = [x for x in old_d if is_broad_plant(x)]
            if dropped:
                pm["deny"] = [x for x in old_d if x not in dropped]
                plant_report.append(f"  {co}: removed {len(dropped)} broad settings/.envrc glob(s)")
        if a.golangci_cache:
            cache = os.path.join(HOME, ".cache/company-isolation", co, "golangci-lint")
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            fs["allowWrite"] = addu(fs.get("allowWrite"), [tilde(cache)])
            golangci_dirs.append((co, cache))
        if not a.no_gh_dir:
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            fs["allowWrite"] = addu(fs.get("allowWrite"), [tilde(os.path.join(a.gh_dir_root, co))])
        if a.company_bin or a.watchman_off:
            pm = ns.setdefault("permissions", {})
            pm["deny"] = addu(pm.get("deny"), [f"Edit({tilde(a.bin_root)}/**)"])
        if a.watchman_off:
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), [tilde(a.bin_root)])
        if a.env_reads:
            import re
            pm = ns.setdefault("permissions", {})
            skip_s = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
            want, seen = [], set()
            for g in find_git_dirs(roots[co], skip_s):
                top, wts = checkouts(g)
                for d in [top] + wts:
                    rd = os.path.realpath(d)
                    if rd in seen or not any(inside(rd, r2) for r2 in roots[co]) or any(inside(rd, x) for x in skip_s):
                        continue
                    seen.add(rd)
                    cand, bad = secret_scan(rd, skip_s)
                    for f in cand:
                        want += [f"Read(//{f.lstrip('/')})", f"Edit(//{f.lstrip('/')})"]
                    for f in bad:
                        warn.append(f"{co}: {tilde(f)} is tracked in git and matches the secret list: sessions can't read it, "
                                    "so git status prints 'Operation not permitted' for it. Untrack it (it is in git history)")
            old = pm.get("deny") or []
            stale = []
            for x in old:
                m = re.fullmatch(r"(?:Read|Edit)\(//(.+)\)", x)
                if m and secret_candidate(os.path.basename(m.group(1))) and any(inside("/" + m.group(1), r2) for r2 in roots[co]) \
                        and x not in want:
                    stale.append(x)
                elif env_wild(x) or public_env_deny(x):
                    stale.append(x)
            pm["deny"] = addu([x for x in old if x not in stale], SECRET_DENY + want)
            secret_report.append(f"  {co}: {len(seen)} checkout(s), {len(want) // 2} untracked secret file(s) denied by path"
                                 + (f", {len(stale)} stale rule(s) removed" if stale else ""))
            for i in range(0, len(want), 2):
                secret_report.append(f"    {tilde('/' + want[i][7:-1])}")
        if a.crisol_artifacts:
            pm = ns.setdefault("permissions", {})
            pm["allow"] = addu(pm.get("allow"), CRISOL_ALLOW)
            for x in pm.get("deny") or []:
                if "docs/ai" in x and "state.json" not in x:
                    warn.append(f"{co}: deny rule {x} overrides the Crisol artifact allow rules")
        if a.guard_denies and co not in a.guard_skip:
            pm = ns.setdefault("permissions", {})
            had = set(pm.get("deny") or [])
            pm["deny"] = addu(pm.get("deny"), GUARD_DENY)
            guard_report.append(f"  {co}: {len([x for x in GUARD_DENY if x not in had])} new deny rule(s) of {len(GUARD_DENY)}")
        elif a.guard_denies:
            guard_report.append(f"  {co}: left out (--guard-skip)")
        if co in allows:
            pm = ns.setdefault("permissions", {})
            up = us.get("permissions") or {}
            winners = (pm.get("deny") or []) + (pm.get("ask") or []) + (up.get("deny") or []) + (up.get("ask") or [])
            lines = []
            scopes, left = read_scopes(co, roots)
            add, done = [], set()
            for repo, rules in allows[co].items():
                for r in rules:
                    rs = [f"Read(//{p.lstrip('/')}/**)" for p in scopes] if r in ALLOW_TOOLS else [r]
                    for x in rs:
                        if x not in add:
                            add.append(x)
                    if r in ALLOW_TOOLS and r not in done:
                        done.add(r)
                        lines.append(f"  {co}: {r} (from {repo}) narrowed to the company's own folders: "
                                            + ", ".join(tilde(p) for p in scopes))
                        for p in left:
                            lines.append(f"    left out (holds another company): {tilde(p)}")
                    w = shadowed_by(r, winners)
                    if w:
                        lines.append(f"  {co}: {r} (from {repo}) overlaps {w}, which wins where both match")
            new_rules = [x for x in add if x not in (pm.get("allow") or [])]
            pm["allow"] = addu(pm.get("allow"), add)
            allow_report.extend([f"  {co}: {len(add)} allow rule(s) from {', '.join(allows[co])}; {len(new_rules)} new"] + lines)
        if a.orca_runtime_read:
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            fs["allowRead"] = addu(fs.get("allowRead"), [a.orca_file])
            fs["denyWrite"] = addu(fs.get("denyWrite"), [a.orca_file])
            pm = ns.setdefault("permissions", {})
            pm["deny"] = addu(pm.get("deny"), [f"Edit({a.orca_file})"])
        if a.husky_scope:
            pm = ns.setdefault("permissions", {})
            skip_h = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
            want, parents = [], []
            for g in find_git_dirs(roots[co], skip_h):
                top, wts = checkouts(g)
                for w in wts:
                    par = os.path.dirname(w)
                    if any(inside(par, r2) for r2 in roots[co]) and not any(inside(par, x) for x in skip_h) and par not in parents:
                        parents.append(par)
                want.append(top)
            rules = [husky_rule(p, True) for p in parents] + [husky_rule(t) for t in want if os.path.dirname(t) not in parents]
            import re
            old = pm.get("deny") or []
            stale = []
            for x in old:
                m = re.fullmatch(r"Edit\(//(.+?)(/\*)?/\.husky/\*\*\)", x)
                if x == HUSKY_ALL or (m and any(inside("/" + m.group(1), r2) for r2 in roots[co]) and x not in rules):
                    stale.append(x)
            pm["deny"] = addu([x for x in old if x not in stale], rules)
            husky_report.append(f"  {co}: {len(want)} checkout(s), {len(parents)} worktree folder(s) -> {len(rules)} .husky rule(s)"
                                + (f", {len(stale)} stale removed" if stale else ""))
        if a.gh_actions_logs:
            net = ns.setdefault("sandbox", {}).setdefault("network", {})
            if "github.com" in (net.get("allowedDomains") or []):
                net["allowedDomains"] = addu(net.get("allowedDomains"), GH_LOG_HOSTS)
                gh_log_report.append(co)
        if a.orca_helper:
            ex, ask_, dw_, ed = orca_rules(a.bin_root, co)
            sb = ns.setdefault("sandbox", {})
            sb["excludedCommands"] = addu(sb.get("excludedCommands"), ex)
            fs = sb.setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), dw_)
            pm = ns.setdefault("permissions", {})
            pm["ask"] = addu(pm.get("ask"), ask_)
            pm["deny"] = addu(pm.get("deny"), ed)
            if any(x.startswith("Bash(orca-session") or x.startswith(f"Bash({helper_path(a.bin_root, co)}")
                   for x in pm.get("allow", []) or []):
                warn.append(f"{co}: allow rule for orca-session found; the ask rule still wins")
        if a.orca_status:
            ex, ask_, dw_, ed = status_rules(a.bin_root, co)
            sb = ns.setdefault("sandbox", {})
            sb["excludedCommands"] = addu(sb.get("excludedCommands"), ex)
            fs = sb.setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), dw_)
            pm = ns.setdefault("permissions", {})
            pm["ask"] = addu(pm.get("ask"), ask_)
            pm["deny"] = addu(pm.get("deny"), ed)
            if any(x.startswith("Bash(orca-status") or x.startswith(f"Bash({helper_path(a.bin_root, co, 'orca-status')}")
                   for x in pm.get("allow", []) or []):
                warn.append(f"{co}: allow rule for orca-status found; the ask rule still wins")
        if a.crisol_helpers:
            ex, ask_, dw_, ed = crisol_rules(a.bin_root, co, a.crisol_templates)
            sb = ns.setdefault("sandbox", {})
            sb["excludedCommands"] = addu(sb.get("excludedCommands"), ex)
            fs = sb.setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), dw_)
            pm = ns.setdefault("permissions", {})
            pm["ask"] = addu(pm.get("ask"), ask_)
            pm["deny"] = addu(pm.get("deny"), ed)
            for n in CRISOL_TOOLS:
                if any(x.startswith(f"Bash({n}") or x.startswith(f"Bash({helper_path(a.bin_root, co, n)}")
                       for x in pm.get("allow", []) or []):
                    warn.append(f"{co}: allow rule for {n} found; the ask rule still wins")
        if a.cryptospace_core_pytest and co == CRYPTOSPACE:
            ex, ask_, dw_, ed, ev = core_pytest_rules(a.bin_root, co)
            sb = ns.setdefault("sandbox", {})
            sb["excludedCommands"] = addu(sb.get("excludedCommands"), ex)
            fs = sb.setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), dw_)
            pm = ns.setdefault("permissions", {})
            pm["ask"] = addu(pm.get("ask"), ask_)
            pm["deny"] = addu(pm.get("deny"), ed + ev)
            if any(x.startswith(f"Bash({CORE_PYTEST}") or x.startswith(f"Bash({helper_path(a.bin_root, co, CORE_PYTEST)}")
                   for x in pm.get("allow", []) or []):
                warn.append(f"{co}: allow rule for {CORE_PYTEST} found; the ask rule still wins")
        if a.cryptospace_core_just and co == CRYPTOSPACE:
            ex, ask_, dw_, ed, ev = core_just_rules(a.bin_root, co)
            sb = ns.setdefault("sandbox", {})
            sb["excludedCommands"] = addu(sb.get("excludedCommands"), ex)
            fs = sb.setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), dw_)
            pm = ns.setdefault("permissions", {})
            pm["ask"] = addu(pm.get("ask"), ask_)
            pm["deny"] = addu(pm.get("deny"), ed + ev)
            if any(x.startswith(f"Bash({CORE_JUST}") or x.startswith(f"Bash({helper_path(a.bin_root, co, CORE_JUST)}")
                   for x in pm.get("allow", []) or []):
                warn.append(f"{co}: allow rule for {CORE_JUST} found; the ask rule still wins")
        if co in ops:
            kube, aws, ex = ops[co]
            obin = os.path.join(a.bin_root, co, "ops")
            osp = os.path.join(os.path.dirname(os.path.dirname(sp)), ".claude", "ops-settings.json")
            paths = [osp, obin, os.path.join(a.bin_root, co, "ops-claude")]
            pm = ns.setdefault("permissions", {})
            pm["deny"] = addu(pm.get("deny"), [f"Edit({tilde(osp)})"])
            fs = ns.setdefault("sandbox", {}).setdefault("filesystem", {})
            fs["denyWrite"] = addu(fs.get("denyWrite"), [tilde(osp)])
            gcmd = f'"{a.helper_python}" "{os.path.join(obin, "ops-guard.py")}" {co}'
            wrapper = os.path.join(obin, EXEC_WRAPPER) if ex else None
            if ex:
                # round 18: wall sessions never use the exec identity or the wrapper
                wd, wr, _, _, kdeny = exec_rules(a.env_dir, co, ex, wrapper)
                pm["deny"] = addu(pm["deny"], wd + kdeny)
                fs["denyRead"] = addu(fs.get("denyRead"), wr)
                gcmd += f' --exec-config "{os.path.join(obin, "exec.json")}"'
            ops_out[co] = (osp, obin, ops_overlay(ns, co, kube, aws, a.env_dir, gcmd, paths, ex, wrapper))
        plan.stage(sp, dump(ns), old_obj=s, new_obj=ns)

    # ---- gh config folders -------------------------------------------------------------------
    if not a.no_gh_dir:
        bl = [exp(x) for x in (us.get("sandbox", {}).get("filesystem", {}) or {}).get("denyRead", []) or []]
        for x in bl:
            if inside(a.gh_dir_root, x):
                warn.append(f"{tilde(a.gh_dir_root)} is under the user denyRead {tilde(x)}; gh cannot read it in sessions")
        for co in sel:
            if os.path.isfile(exp(comps[co].get("settings", ""))):
                f = os.path.join(a.gh_dir_root, co, "config.yml")
                if not os.path.exists(f):
                    plan.stage(f, GH_SEED, 0o600)
                else:
                    say(f"= {tilde(f)} (exists, left as is)")

    # ---- SSH remotes and HTTPS orgs ------------------------------------------------------------
    https = load(a.https_orgs) if a.https_orgs else {}
    for co in https:
        if co not in comps:
            die(f"--https-orgs names {co}, which is not in the map")
        for h in https[co]:
            if h not in HOSTS:
                die(f"--https-orgs {co}: unsupported host {h}")
    claimed = {}
    for co in comps:
        for k, v in git_cfg(os.path.join(a.gitconfig_dir, f"{co}.gitconfig"), r"^url\..*\.insteadof$") + \
                git_cfg(os.path.join(a.gitconfig_dir, f"{co}.session.gitconfig"), r"^url\..*\.insteadof$"):
            o = ssh_org(v)
            if o:
                claimed.setdefault(o, set()).add(co)
    ssh_report = []
    for co in sel:
        sp = exp(comps[co].get("settings", ""))
        if not os.path.isfile(sp):
            continue
        cdir = os.path.dirname(os.path.dirname(sp))
        envrc = open(os.path.join(cdir, ".envrc")).read() if os.path.isfile(os.path.join(cdir, ".envrc")) else ""
        hosts = (load(sp).get("sandbox", {}).get("network", {}) or {}).get("allowedDomains", []) or []
        skip = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
        found = {}
        for g in find_git_dirs(roots[co], skip):
            for k, v in git_cfg(os.path.join(g, "config"), r"^remote\..*\.url$"):
                o = ssh_org(v)
                if o:
                    found.setdefault(o, []).append(tilde(os.path.dirname(g)))
        want = {(h, org) for h, orgs in https.get(co, {}).items() for org in orgs}
        gcf = os.path.join(a.gitconfig_dir, f"{co}.session.gitconfig")
        add = []
        for o in sorted(set(found) | want):
            h, org = o
            n = len(found.get(o, []))
            var, user, tf = HOSTS.get(h, (None, None, None))
            if co in claimed.get(o, set()):
                st = "HTTPS already configured"
            elif claimed.get(o):
                st = f"org belongs to {'/'.join(sorted(claimed[o]))}; left on SSH"
            elif o not in want:
                st = "left on SSH (not in --https-orgs)"
            elif not var:
                st = "unsupported host; left on SSH"
            elif not os.path.exists(os.path.join(a.env_dir, co, tf)):
                st = f"PENDING: no {tf} in {tilde(os.path.join(a.env_dir, co))} ({var} unset in sessions); left on SSH"
            elif var not in envrc:
                st = f"PENDING: .envrc does not export {var}; left on SSH"
            elif h not in hosts:
                st = f"PENDING: sandbox does not allow {h}; left on SSH"
            else:
                st = f"HTTPS with {var} (added)"
                add.append((h, org, var, user))
            ssh_report.append(f"  {co}: {h}:{org} ({n} repo(s)): {st}")
        if add:
            t = open(gcf).read() if os.path.isfile(gcf) else (
                f"# {co}: git rules for Claude sessions only. The claude launcher adds this file with\n"
                "# GIT_CONFIG_COUNT; ~/.gitconfig does not include it, so git outside sessions is unchanged.\n")
            if t and not t.endswith("\n"):
                t += "\n"
            resets = {k for k, v in git_cfg(gcf, r"^credential\..*\.helper$") if v == ""}
            for h, org, var, user in add:
                t += f"# {h}/{org}: HTTPS with this company's {var} from the env (no token on disk)\n"
                if f"credential.https://{h}.helper" not in resets:
                    t += (f'[credential "https://{h}"]\n'
                          "\t# empty value resets earlier helpers (Apple git's osxkeychain) for this host, so tokens are never cached\n"
                          "\thelper =\n")
                    resets.add(f"credential.https://{h}.helper")
                t += (f'[url "https://{h}/{org}/"]\n\tinsteadOf = git@{h}:{org}/\n\tinsteadOf = ssh://git@{h}/{org}/\n'
                      f'[credential "https://{h}/{org}/"]\n\thelper = !~/.config/git/company/token-helper.sh {var} {user}\n')
            plan.stage(gcf, t, 0o644)

    # ---- company tools -------------------------------------------------------------------------
    bins = {}
    if a.company_bin:
        for co in sel:
            src = os.path.join(a.company_bin, co)
            if os.path.isdir(src):
                for f in sorted(os.listdir(src)):
                    if os.path.isfile(os.path.join(src, f)):
                        bins.setdefault(co, []).append(f)
                        plan.stage(os.path.join(a.bin_root, co, f), open(os.path.join(src, f)).read(), 0o755)

    watchman_stubs = []
    if a.watchman_off:
        for co in sel:
            if os.path.isfile(exp(comps[co].get("settings", ""))):
                h = helper_path(a.bin_root, co, "watchman")
                plan.stage(h, WATCHMAN_STUB, 0o555)
                watchman_stubs.append((co, h))

    # ---- Orca helper -------------------------------------------------------------------------
    helpers = []
    if a.orca_helper:
        src = open(helper_src).read()
        if not os.path.exists(a.orca_cli):
            warn.append(f"Orca CLI {a.orca_cli} not found; orca-session will report that it cannot run it")
        for co in sel:
            if not os.path.isfile(exp(comps[co].get("settings", ""))):
                continue
            h = helper_path(a.bin_root, co)
            t = src
            for k, v in (("@PYTHON@", a.helper_python), ("@COMPANY@", co), ("@MAP@", os.path.abspath(a.map)),
                         ("@ORCA_CLI@", a.orca_cli), ("@ORCA_FILE@", exp(a.orca_file)), ("@SELF@", h)):
                if any(c in v for c in '"\\\n'):
                    die(f"unsupported character in {k} value {v}")
                t = t.replace(k, v)
            plan.stage(h, t, 0o555)
            helpers.append((co, h))

    # ---- orca-status (round 19, read only) ----------------------------------------------------
    status_helpers = []
    if a.orca_status:
        src = open(status_src).read()
        if not os.path.exists(a.orca_cli):
            warn.append(f"Orca CLI {a.orca_cli} not found; orca-status will report that it cannot run it")
        for co in sel:
            if not os.path.isfile(exp(comps[co].get("settings", ""))):
                continue
            h = helper_path(a.bin_root, co, "orca-status")
            t = src
            for k, v in (("@PYTHON@", a.helper_python), ("@COMPANY@", co), ("@MAP@", os.path.abspath(a.map)),
                         ("@ORCA_CLI@", a.orca_cli), ("@ORCA_FILE@", exp(a.orca_file)), ("@SELF@", h),
                         ("@PS@", a.ps_bin)):
                if any(c in v for c in '"\\\n'):
                    die(f"unsupported character in {k} value {v}")
                t = t.replace(k, v)
            plan.stage(h, t, 0o555)
            status_helpers.append((co, h))

    # ---- ops role (round 15) -------------------------------------------------------------------
    ops_report = []
    if a.ops_role:
        def src_of(n):
            return next((p for p in (os.path.join(here, n), os.path.join(here, "..", "lib", n)) if os.path.isfile(p)), None) \
                or die(f"{n} not found next to this script or in ../lib")
        wsrc, gsrc, rsrc = open(src_of("ops-claude.in")).read(), open(src_of("ops-guard.py")).read(), open(src_of("ops.md")).read()
        ksrc = None
        for co, (osp, obin, ov) in ops_out.items():
            kube, aws, ex = ops[co]
            h = helper_path(a.bin_root, co, "ops-claude")
            ed = os.path.join(a.env_dir, co)
            vals = {"@CO@": co, "@OPS_SETTINGS@": osp, "@ROLE@": os.path.join(obin, "ops.md"), "@OPS_BIN@": obin,
                    "@LAUNCHER@": a.launcher, "@DIRENV@": a.direnv_bin, "@SELF@": h,
                    "@KUBECONFIG@": os.path.join(ed, kube["kubeconfig"]) if kube else "",
                    "@AWS_PROFILE@": aws["profile"] if aws else "", "@AWS_CONFIG@": os.path.join(ed, aws["config"]) if aws else "",
                    "@ROOTS@": ":".join(roots[co])}
            t = wsrc
            for k, v in vals.items():
                if any(c in v for c in '"\\\n$`'):
                    die(f"unsupported character in {k} value {v}")
                t = t.replace(k, v)
            plan.stage(h, t, 0o555)
            plan.stage(os.path.join(obin, "ops-guard.py"), gsrc, 0o555)
            plan.stage(os.path.join(obin, "ops.md"), ops_role_text(rsrc, co, ex, os.path.join(obin, EXEC_WRAPPER)), 0o444)
            exec_note = ""
            if ex:
                xsrc = open(src_of("kubectl-exec.in")).read()
                xk = os.path.join(ed, ex["kubeconfig"])
                xvals = (("__CO__", co), ("__NAMESPACE__", ex["namespace"]), ("__KUBECONFIG__", xk),
                         ("__CONTEXT__", ex["context"]), ("__KUBECTL__", a.kubectl_bin),
                         ("__AUDIT__", os.path.join(OPS_AUDIT_DIR, f"{co}-exec.log")),
                         ("__RENEW__", "~/agent-isolation-kubectl-ro/renew-exec-token.sh (ops/cryptospace/renew-exec-token.sh)"))
                for k, v in xvals:
                    if any(c in v for c in '"\\\n$`'):
                        die(f"unsupported character in {k} value {v}")
                    xsrc = xsrc.replace(k, v)
                plan.stage(os.path.join(obin, EXEC_WRAPPER), xsrc, 0o555)
                plan.stage(os.path.join(obin, "exec.json"),
                           dump({"company": co, "namespace": ex["namespace"], "wrapper": os.path.join(obin, EXEC_WRAPPER)}), 0o444)
                have = os.path.isfile(xk)
                if not have:
                    warn.append(f"{co}: exec kubeconfig {tilde(xk)} does not exist; kubectl-exec fails closed until the exec "
                                "ServiceAccount exists (ops/cryptospace/exec-serviceaccount.yaml, needs Enrique's yes) and "
                                "renew-exec-token.sh writes it")
                exec_note = (f"; exec ask via {tilde(os.path.join(obin, EXEC_WRAPPER))} into {ex['namespace']} "
                             f"({tilde(xk)} {'present' if have else 'missing: fails closed'})")
            plan.stage(osp, dump(ov), 0o444)
            if kube:
                ksrc = ksrc or open(src_of("kubectl-ro.in")).read()
                kt = ksrc
                for k, v in (("__CO__", co), ("__KUBECONFIG__", vals["@KUBECONFIG@"]), ("__CONTEXT__", kube["context"]),
                             ("__KUBECTL__", a.kubectl_bin), ("__AWSDIR__", "")):
                    kt = kt.replace(k, v)
                plan.stage(os.path.join(obin, "kubectl-ro"), kt, 0o555)
                if not os.path.isfile(vals["@KUBECONFIG@"]):
                    warn.append(f"{co}: ops kubeconfig {tilde(vals['@KUBECONFIG@'])} does not exist yet; ops-claude starts with "
                                "Kubernetes off until it is built from the read-only ServiceAccount (docs/ops-role.md)")
            if aws and not os.path.isfile(vals["@AWS_CONFIG@"]):
                warn.append(f"{co}: ops AWS config {tilde(vals['@AWS_CONFIG@'])} does not exist yet; AWS stays off")
            ops_report.append(f"  {co}: {tilde(h)}; settings {tilde(osp)}; kubernetes "
                              f"{'pointer ' + tilde(vals['@KUBECONFIG@']) + ' (' + kube['context'] + ')' if kube else 'off'}; "
                              f"aws {'profile ' + aws['profile'] if aws else 'off'}{exec_note}")

    # ---- crisol-sync and branch-upstream helpers ----------------------------------------------
    crisol_helpers = []
    if a.crisol_helpers:
        if not os.path.isfile(os.path.join(a.crisol_templates, "crisol-feat", "bin", "crisol-sync")):
            warn.append(f"{tilde(a.crisol_templates)}/crisol-feat/bin/crisol-sync not found; crisol-sync will refuse to run")
        if not os.path.exists(a.git_bin):
            warn.append(f"git {a.git_bin} not found; branch-upstream will report that it cannot run it")
        for co in sel:
            if not os.path.isfile(exp(comps[co].get("settings", ""))):
                continue
            for n in CRISOL_TOOLS:
                h = helper_path(a.bin_root, co, n)
                t = open(crisol_src[n]).read()
                for k, v in (("@PYTHON@", a.helper_python), ("@COMPANY@", co), ("@MAP@", os.path.abspath(a.map)),
                             ("@TEMPLATES@", a.crisol_templates), ("@GIT@", a.git_bin), ("@SELF@", h)):
                    if any(c in v for c in '"\\\n'):
                        die(f"unsupported character in {k} value {v}")
                    t = t.replace(k, v)
                plan.stage(h, t, 0o555)
                crisol_helpers.append((co, h))

    # ---- Cryptospace core-pytest helper -------------------------------------------------------
    core_pytest_helpers = []
    if a.cryptospace_core_pytest:
        if CRYPTOSPACE not in comps:
            warn.append("--cryptospace-core-pytest: cryptospace is not in the company map; skipped")
        elif CRYPTOSPACE not in sel:
            warn.append("--cryptospace-core-pytest: cryptospace not selected (--company); skipped")
        elif not os.path.isfile(exp(comps[CRYPTOSPACE].get("settings", ""))):
            warn.append(f"{CRYPTOSPACE}: settings file missing; core-pytest not installed")
        else:
            if not os.path.exists(a.docker_bin):
                warn.append(f"docker {a.docker_bin} not found; core-pytest will report that it cannot run it")
            if not os.path.exists(a.git_bin):
                warn.append(f"git {a.git_bin} not found; core-pytest will report that it cannot run it")
            h = helper_path(a.bin_root, CRYPTOSPACE, CORE_PYTEST)
            src = open(core_pytest_src).read()
            for k, v in (("@PYTHON@", a.helper_python), ("@COMPANY@", CRYPTOSPACE),
                         ("@MAP@", os.path.abspath(a.map)), ("@DOCKER@", a.docker_bin),
                         ("@GIT@", a.git_bin), ("@SELF@", h)):
                if any(c in v for c in '"\
'):
                    die(f"unsupported character in {k} value {v}")
                src = src.replace(k, v)
            plan.stage(h, src, 0o555)
            core_pytest_helpers.append((CRYPTOSPACE, h))

    # ---- Cryptospace core-just helper (round 16) ----------------------------------------------
    core_just_helpers = []
    if a.cryptospace_core_just:
        if CRYPTOSPACE not in comps:
            warn.append("--cryptospace-core-just: cryptospace is not in the company map; skipped")
        elif CRYPTOSPACE not in sel:
            warn.append("--cryptospace-core-just: cryptospace not selected (--company); skipped")
        elif not os.path.isfile(exp(comps[CRYPTOSPACE].get("settings", ""))):
            warn.append(f"{CRYPTOSPACE}: settings file missing; core-just not installed")
        else:
            for what, v in (("docker", a.docker_bin), ("git", a.git_bin)):
                if not os.path.exists(v):
                    warn.append(f"{what} {v} not found; core-just will report that it cannot run it")
            h = helper_path(a.bin_root, CRYPTOSPACE, CORE_JUST)
            src = open(core_just_src).read()
            for k, v in (("@PYTHON@", a.helper_python), ("@COMPANY@", CRYPTOSPACE),
                         ("@MAP@", os.path.abspath(a.map)), ("@DOCKER@", a.docker_bin),
                         ("@GIT@", a.git_bin), ("@NETWORK@", a.core_network),
                         ("@POSTGRES@", a.core_postgres), ("@SELF@", h)):
                if any(c in v for c in '"\\\n'):
                    die(f"unsupported character in {k} value {v}")
                src = src.replace(k, v)
            plan.stage(h, src, 0o555)
            core_just_helpers.append((CRYPTOSPACE, h))

    # ---- .envrc exports ------------------------------------------------------------------------
    envrcs = []
    if a.envrc_exports:
        import re
        ex = load(a.envrc_exports)
        for co, pairs in ex.items():
            if co not in comps:
                die(f"--envrc-exports names {co}, which is not in the map")
            if co not in sel:
                continue
            cdir = os.path.dirname(os.path.dirname(exp(comps[co].get("settings", ""))))
            ef = os.path.join(cdir, ".envrc")
            if not os.path.isfile(ef):
                warn.append(f"{co}: no {tilde(ef)}; exports not added")
                continue
            t = open(ef).read()
            if not re.search(r'^E="\$HOME/\.company-env/' + re.escape(co) + '"', t, re.M):
                warn.append(f"{co}: {tilde(ef)} does not set E=\"$HOME/.company-env/{co}\"; exports not added")
                continue
            for var, fn in pairs:
                if not re.fullmatch(r"[A-Z_][A-Z0-9_]*", var) or not re.fullmatch(r"[a-z0-9][a-z0-9._-]*", fn):
                    die(f"--envrc-exports {co}: bad entry {var} {fn}")
                if re.search(r"\bexport " + var + "=", t):
                    continue
                line = f'[ -f "$E/{fn}" ] && export {var}="$(cat "$E/{fn}")"\n'
                lines = t.splitlines(True)
                last = max([i for i, l in enumerate(lines) if l.startswith('[ -f "$E/')], default=None)
                if last is None:
                    t = t + ("" if t.endswith("\n") else "\n") + line
                else:
                    lines.insert(last + 1, line)
                    t = "".join(lines)
            before = len(plan.changes)
            plan.stage(ef, t)
            if len(plan.changes) > before:
                envrcs.append(ef)

    # ---- nested .envrc files ------------------------------------------------------------------
    if a.nested_envrc:
        import re
        for co in sel:
            sp = exp(comps[co].get("settings", ""))
            if not os.path.isfile(sp):
                continue
            cdir = os.path.realpath(os.path.dirname(os.path.dirname(sp)))
            cef = os.path.join(cdir, ".envrc")
            ct = open(cef).read() if os.path.isfile(cef) else ""
            want = [l for l in ct.splitlines() if re.match(r"^export (%s)=" % "|".join(ISOLATION_EXPORTS), l)]
            if not any(l.startswith("export CLAUDE_COMPANY_SETTINGS=") for l in want):
                warn.append(f"{co}: {tilde(cef)} does not export CLAUDE_COMPANY_SETTINGS; nested .envrc files not checked")
                continue
            skip_e = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
            for r in roots[co]:
                if not os.path.isdir(r):
                    continue
                if not inside(r, cdir):
                    # a root outside the company folder (Orca workspaces): which .envrc does direnv load there?
                    d, cover = r, None
                    while d != os.path.dirname(d):
                        if os.path.isfile(os.path.join(d, ".envrc")):
                            cover = os.path.join(d, ".envrc")
                            break
                        d = os.path.dirname(d)
                    if cover:
                        envrc_report.append(f"  {co}: root {tilde(r)} is covered by {tilde(cover)}")
                    else:
                        envrc_report.append(f"  {co}: root {tilde(r)} has no .envrc (sessions there need CLAUDE_COMPANY_SETTINGS from the caller)")
                base = r.rstrip("/").count("/")
                for d, subs, files in os.walk(r):
                    if any(inside(d, x) for x in skip_e):
                        subs[:] = []
                        continue
                    subs[:] = [x for x in subs if x not in PRUNE and x != ".git" and not os.path.islink(os.path.join(d, x))
                               and d.count("/") - base < 6]
                    if ".envrc" not in files or os.path.realpath(d) == cdir:
                        continue
                    ef = os.path.join(d, ".envrc")
                    t = open(ef).read()
                    if re.search(r"^\s*source_up\b", t, re.M):
                        envrc_report.append(f"  {co}: {tilde(ef)} uses source_up (inherits the company .envrc)")
                        continue
                    tr = subprocess.run(["git", "-C", d, "ls-files", "--error-unmatch", ".envrc"], capture_output=True, text=True,
                                        env={k: v for k, v in os.environ.items() if not k.startswith("GIT_")})
                    if tr.returncode == 0:
                        warn.append(f"{co}: {tilde(ef)} is committed in a repository and shadows the company .envrc; not changed "
                                    "(Claude sessions started there get no company settings unless the caller sets CLAUDE_COMPANY_SETTINGS)")
                        continue
                    other = re.findall(r'^export CLAUDE_COMPANY_SETTINGS="?([^"\n]*)"?', t, re.M)
                    if other and os.path.realpath(exp(other[-1].replace("$HOME", HOME))) != os.path.realpath(sp):
                        warn.append(f"{co}: {tilde(ef)} points CLAUDE_COMPANY_SETTINGS at {other[-1]}; left as is")
                        continue
                    miss = [l for l in want if not re.search(r"^export %s=" % re.escape(l.split("=", 1)[0][7:]), t, re.M)]
                    if not miss:
                        envrc_report.append(f"  {co}: {tilde(ef)} has the isolation exports")
                        continue
                    nt = t + ("" if t.endswith("\n") or not t else "\n") + "\n" + NESTED_ENVRC_HEAD + "\n".join(miss) + "\n"
                    before = len(plan.changes)
                    plan.stage(ef, nt)
                    if len(plan.changes) > before:
                        envrcs.append(ef)
                    envrc_report.append(f"  {co}: {tilde(ef)} shadows the company .envrc; adds {', '.join(l.split('=', 1)[0][7:] for l in miss)}")

    # ---- golangci-lint cache export --------------------------------------------------------
    if a.golangci_cache:
        import re
        for co, cache in golangci_dirs:
            cdir = os.path.dirname(os.path.dirname(exp(comps[co].get("settings", ""))))
            ef = os.path.join(cdir, ".envrc")
            if not os.path.isfile(ef):
                warn.append(f"{co}: no {tilde(ef)}; GOLANGCI_LINT_CACHE not exported")
                continue
            text = open(ef).read()
            line = f'export GOLANGCI_LINT_CACHE="$HOME/.cache/company-isolation/{co}/golangci-lint"\n'
            if re.search(r"^export GOLANGCI_LINT_CACHE=", text, re.M):
                continue
            if "unset E" in text:
                text = text.replace("unset E", line + "unset E", 1)
            else:
                text = text + ("" if text.endswith("\n") else "\n") + line
            before = len(plan.changes)
            plan.stage(ef, text)
            if len(plan.changes) > before:
                envrcs.append(ef)
            plant_report.append(f"  {co}: GOLANGCI_LINT_CACHE -> {tilde(cache)}")

    # ---- launcher --------------------------------------------------------------------------
    if not (a.no_git_include and a.no_gh_dir and a.no_preamble_gate) or a.company_bin or a.orca_helper or a.orca_status or a.crisol_helpers or a.worktree_git \
            or a.watchman_off or a.cryptospace_core_pytest or a.cryptospace_core_just:
        if not os.path.isfile(a.launcher):
            warn.append(f"launcher {tilde(a.launcher)} missing; per-session git config and GH_CONFIG_DIR not added")
        else:
            t = open(a.launcher).read()
            if not a.no_git_include and "GIT_CONFIG_VALUE_0" not in t:
                if t.count(ANCHOR) != 1:
                    die("launcher layout unexpected (anchor not found once)")
                t = t.replace(ANCHOR, ANCHOR + BLOCK, 1)
            if not a.no_git_include and "session.gitconfig" not in t:
                if t.count(BLOCK) != 1:
                    die("launcher layout unexpected (company git config block not found once)")
                t = t.replace(BLOCK, BLOCK + SESSION_BLOCK, 1)
            if a.worktree_git and "branch.autoSetupMerge" not in t:
                if t.count(GH_ANCHOR) != 1:
                    die("launcher layout unexpected (command claude line not found once)")
                t = t.replace(GH_ANCHOR, GIT_DEFAULTS_BLOCK + GH_ANCHOR, 1)
            if not a.no_preamble_gate and "CLAUDE_COMPANY=" not in t:
                if t.count(GH_ANCHOR) != 1:
                    die("launcher layout unexpected (command claude line not found once)")
                t = t.replace(GH_ANCHOR, CO_BLOCK + GH_ANCHOR, 1)
            if not a.no_gh_dir and "gh-company/$co" not in t:
                if t.count(GH_ANCHOR) != 1:
                    die("launcher layout unexpected (command claude line not found once)")
                t = t.replace(GH_ANCHOR, GH_BLOCK + GH_ANCHOR, 1)
            if (a.company_bin or a.orca_helper or a.orca_status or a.crisol_helpers or a.watchman_off or a.cryptospace_core_pytest
                or a.cryptospace_core_just) and "company-bin/$co" not in t:
                if t.count(GH_ANCHOR) != 1:
                    die("launcher layout unexpected (command claude line not found once)")
                t = t.replace(GH_ANCHOR, BIN_BLOCK + GH_ANCHOR, 1)
            plan.stage(a.launcher, t)

    # ---- SessionStart preamble gate -----------------------------------------------------------
    if not a.no_preamble_gate:
        ph = a.preamble_hook
        if not os.path.isfile(ph):
            say(f"= {tilde(ph)} (not present, nothing to gate)")
        else:
            t = open(ph).read()
            if "CLAUDE_COMPANY" not in t:
                lines = t.splitlines(True)
                i = 1 if lines and lines[0].startswith("#!") else 0
                while i < len(lines) and lines[i].startswith("#"):
                    i += 1
                t = "".join(lines[:i]) + "\n" + PREAMBLE_GATE + "".join(lines[i:])
            plan.stage(ph, t)

    # ---- repo-level rules (report only) ----------------------------------------------------
    say("")
    say("[repositories per company]")
    for co, n in repo_report:
        say(f"  {co}: {n} repositories get .git write access")
    say("[repo-level deny rules (left as they are)]")
    hits = 0
    for co in sel:
        if a.no_git_write:
            break
        skip = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
        for g in find_git_dirs(roots[co], skip):
            rs = os.path.join(os.path.dirname(g), ".claude/settings.json")
            if os.path.isfile(rs):
                try:
                    d = load(rs).get("permissions", {}).get("deny", []) or []
                except (ValueError, OSError):
                    continue
                h = [x for x in d if any(k in x for k in ("glab mr merge", "glab ci", "gh pr merge", "state.json"))]
                if h:
                    hits += 1
                    say(f"  {co}: {tilde(rs)}: {'  '.join(h)}")
    if not hits:
        say("  none")
    say("")
    say("[dead Write(...) denies converted to Edit(...)]")
    for l in fixes_report or ["  none"]:
        say(l)
    say("[committed repo Write(...) denies mirrored at company level (repo files unchanged)]")
    for l in mirror_report or ["  none"]:
        say(l)
    say("[company tools]")
    for co in sel:
        if bins.get(co):
            say(f"  {co}: {', '.join(bins[co])} in {tilde(os.path.join(a.bin_root, co))} (on the session PATH)")
    if not bins:
        say("  none")
    say("[orca runtime file]")
    if a.orca_runtime_read:
        say(f"  readable in company sessions: {a.orca_file} (one file; write and Edit denied)")
        if any(x.startswith("Read(") and a.orca_file.startswith(x[5:-1].rstrip("*").rstrip("/") + "/")
               for x in (us.get("permissions", {}).get("deny", []) or [])):
            warn.append("user permissions deny Read() on the Orca folder; the Read tool stays blocked for the runtime file (Bash can read it)")
    else:
        say("  not opened (no --orca-runtime-read)")
    say("[GitHub Actions log host]")
    if a.gh_actions_logs:
        say(f"  {', '.join(GH_LOG_HOSTS)} for: {', '.join(gh_log_report) or 'no company allows github.com'}")
    else:
        say("  not added (no --gh-actions-logs)")
    say("[worktree git]")
    if a.worktree_git:
        say("  sessions: branch.autoSetupMerge=false, push.default=current (launcher, GIT_CONFIG_COUNT)")
        for co, r, wtc, n in wt_report:
            if wtc:
                say(f"  {co}: {r}: extensions.worktreeConfig on; config.worktree of its {n} worktree(s) stays denied")
        for co, x in wt_dropped:
            say(f"  {co}: dropped denyWrite {x}")
        if not wt_dropped:
            say("  no config.worktree denyWrite dropped")
    else:
        say("  not changed (no --worktree-git)")
    say("[.husky scope]")
    if a.husky_scope:
        for l in husky_report or ["  no change"]:
            say(l)
    else:
        say("  not changed (no --husky-scope)")
    say("[env file denies]")
    if a.env_templates:
        say(f"  every company: {', '.join(x[8:-1] for x in ENV_DENY)}")
        for l in env_report:
            say(l)
        for co in sel:
            rp = [r2 for r2 in roots[co]]
            skip_r = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
            for f in repo_settings_files(rp, skip_r):
                try:
                    d0 = load(f).get("permissions", {}).get("deny", []) or []
                except (ValueError, OSError):
                    continue
                h = [x for x in d0 if x.startswith("Read(") and (".env.*" in x or ".env*" in x)]
                repo0 = os.path.dirname(os.path.dirname(f))
                try:
                    with open(os.path.join(repo0, "package.json")) as pf:
                        scripts = (json.load(pf).get("scripts") or {})
                except (OSError, ValueError, AttributeError):
                    scripts = {}
                el = sorted(k for k, v in scripts.items() if isinstance(v, str) and "expo lint" in v and "EXPO_NO_DOTENV" not in v)
                if el and any(x.startswith("Read(") and ".env" in x for x in d0):
                    say(f"  {co}: {tilde(os.path.join(repo0, 'package.json'))}: script(s) {', '.join(el)} run expo lint, which"
                        " loads .env files and stops with EPERM on the denied .env (it skips only ENOENT/EACCES)."
                        " Proposed repository change: EXPO_NO_DOTENV=1 expo lint (lint needs no env values)")
                if h:
                    repo = os.path.dirname(os.path.dirname(f))
                    try:
                        tr = subprocess.run(["git", "-C", repo, "ls-files", "--", ".env.*", "**/.env.*"], capture_output=True,
                                            text=True, timeout=10).stdout.split()
                    except (OSError, subprocess.SubprocessError):
                        tr = []
                    say(f"  {co}: committed in {tilde(f)}: {', '.join(h)} (blocks reading .env.example; fix in the repository)")
                    if tr:
                        say(f"    tracked files it makes unreadable: {', '.join(tr[:8])}{' ...' if len(tr) > 8 else ''}: git status"
                            " and git diff print 'Operation not permitted' for them, which breaks lint-staged (husky"
                            " pre-commit), and expo/dotenv can't load them (EPERM). Proposed repository change: replace"
                            " Read(./.env.*) with Read(./.env.local) and Read(./.env.*.local) (keep Read(./.env) and the"
                            " Edit/Write denies); tracked files are in git history anyway")
    else:
        say("  not changed (no --env-templates)")
    say("[secret files (round 11)]")
    if a.env_reads:
        say(f"  every company: Read and Edit {', '.join(SECRET_FILES)} (any depth); tracked env files stay readable")
        for l in secret_report:
            say(l)
        for co in sel:
            skip_r = [r2 for o, rs in roots.items() if o != co for r2 in rs if any(inside(r2, x) and r2 != x for x in roots[co])]
            for f in repo_settings_files(roots[co], skip_r):
                if not f.endswith("/.claude/settings.json"):
                    continue
                try:
                    pr = load(f).get("permissions") or {}
                except (ValueError, OSError):
                    continue
                n = sum(len(pr.get(k) or []) for k in ("allow", "deny", "ask"))
                if n or "defaultMode" in pr:
                    say(f"  {co}: committed {tilde(f)}: {n} permission rule(s){', defaultMode ' + str(pr.get('defaultMode')) if 'defaultMode' in pr else ''}."
                        " Proposed repository change: drop the permissions block (the company settings carry the secret"
                        " denies, merge denies and git rules)")
    else:
        say("  not changed (no --env-reads)")
    say("[scoped settings/.envrc globs (round 13)]")
    if a.scope_guard_globs:
        for l in plant_report or ["  no change"]:
            if l.startswith("  user:") or "broad" in l:
                say(l)
        if not any(l.startswith("  user:") or "broad" in l for l in plant_report):
            say("  no change")
    else:
        say("  not changed (no --scope-guard-globs)")
    say("[golangci-lint cache (round 13)]")
    if a.golangci_cache:
        for co, cache in golangci_dirs:
            say(f"  {co}: allowWrite {tilde(cache)}; export GOLANGCI_LINT_CACHE")
    else:
        say("  not changed (no --golangci-cache)")
    say("[pnpm lock folders]")
    if a.pnpm_locks:
        say(f"  user allowWrite: {', '.join(pnpm_lock_paths(a.pnpm_uid, a.pnpm_tmp))}")
    else:
        say("  not changed (no --pnpm-locks)")
    say("[watchman]")
    for co, h in watchman_stubs:
        say(f"  {co}: {tilde(h)} (stub, exits 1; jest/metro crawl without watchman)")
    if not watchman_stubs:
        say("  not changed (no --watchman-off)")
    say("[crisol artifacts]")
    if a.crisol_artifacts:
        say(f"  every company allows: {', '.join(CRISOL_ALLOW)}")
    else:
        say("  not changed (no --crisol-artifacts)")
    say("[ops role (round 15)]")
    if a.ops_role:
        for l in ops_report or ["  no company in --ops-config"]:
            say(l)
        if ops_report:
            say("  open: orca terminal create --worktree path:<abs> --title ops --command ~/.claude/company-bin/<co>/ops-claude --json")
    else:
        say("  not changed (no --ops-role)")
    say("[guard denies (round 12)]")
    if a.guard_denies:
        say(f"  rules: {', '.join(GUARD_DENY)}")
        for l in guard_report:
            say(l)
    else:
        say("  not changed (no --guard-denies)")
    say("[company allows (round 12)]")
    if a.company_allows:
        for l in allow_report or ["  no company in the file"]:
            say(l)
    else:
        say("  not changed (no --company-allows)")
    say("[nested .envrc]")
    if a.nested_envrc:
        for l in envrc_report or ["  none found"]:
            say(l)
    else:
        say("  not checked (no --nested-envrc)")
    say("[orca helper]")
    for co, h in helpers:
        say(f"  {co}: {tilde(h)} (excluded from the sandbox only as this exact path; Claude asks every time)")
    if not helpers:
        say("  not installed (no --orca-helper)")
    say("[orca-status helper, read only]")
    for co, h in status_helpers:
        say(f"  {co}: {tilde(h)} (read only: terminal/agent/worktree list, ~/.claude/sessions, ps; "
            "excluded from the sandbox only as this exact path; Claude asks every time)")
    if not status_helpers:
        say("  not installed (no --orca-status)")
    say("[crisol-sync and branch-upstream helpers]")
    for co, h in crisol_helpers:
        say(f"  {co}: {tilde(h)} (excluded from the sandbox only as this exact path; Claude asks every time)")
    if crisol_helpers:
        say(f"  {tilde(a.crisol_templates)}: denyWrite and Edit deny in every company (crisol-sync runs that code)")
    else:
        say("  not installed (no --crisol-helpers)")
    say("[cryptospace core-pytest]")
    for co, h in core_pytest_helpers:
        say(f"  {co}: {tilde(h)} (excluded from the sandbox only as this exact path; Claude asks every time;"
            " env files stay in the main checkout, Read/Edit **/.envs/** denied)")
    if not core_pytest_helpers:
        say("  not installed (no --cryptospace-core-pytest, or cryptospace not in the map/selection)")
    say("[cryptospace core-just]")
    for co, h in core_just_helpers:
        say(f"  {co}: {tilde(h)} (manage check, makemigrations --check, schema-v4, schema-v4-check, pytest,"
            f" capture; excluded from the sandbox only as this exact path; Claude asks every time; joins"
            f" {a.core_network}, needs {a.core_postgres} running; Read/Edit **/.envs/** and //**/.envs/** denied)")
    if not core_just_helpers:
        say("  not installed (no --cryptospace-core-just, or cryptospace not in the map/selection)")
    say("[SSH remotes]")
    for l in ssh_report or ["  none"]:
        say(l)
    say("[warnings]")
    for w in warn or ["none"]:
        say(f"  ! {w}" if warn else "  none")
    say("")
    if apply:
        if plan.manifest:
            os.makedirs(a.manifest_dir, exist_ok=True)
            with open(os.path.join(a.manifest_dir, f"{ts}.json"), "w") as f:
                f.write(dump(plan.manifest))
            if a.golangci_cache:
                for co, d in golangci_dirs:
                    try:
                        os.makedirs(d, mode=0o700, exist_ok=True)
                    except OSError:
                        pass
            if a.pnpm_locks:
                for d in pnpm_lock_paths(a.pnpm_uid, a.pnpm_tmp):
                    if d.startswith("/private/") and os.path.exists(d[8:]):
                        continue
                    try:
                        os.makedirs(d, mode=0o700, exist_ok=True)
                    except OSError:
                        pass
            for ef in envrcs:
                if shutil.which("direnv"):
                    r = subprocess.run(["direnv", "allow", ef], capture_output=True, text=True)
                    say(f"direnv allow {tilde(ef)}: {'ok' if r.returncode == 0 else 'FAILED ' + r.stderr.strip()}")
                else:
                    say(f"direnv not found; run: direnv allow {tilde(ef)}")
            say(f"applied ({len(plan.changes)} change(s)). rollback: APPLY=1 python3 {sys.argv[0]} rollback {ts}")
            say("next: restart each company's Claude sessions (new terminal, cd to the company folder, claude)")
        else:
            say("applied (0 change(s)); nothing to roll back")
    else:
        say(f"{len(plan.changes)} change(s). Dry run only, nothing written. Apply with: APPLY=1 python3 {sys.argv[0]}")


def repo_settings_files(roots_, skip):
    """active .claude/settings.json and settings.local.json of repos and worktrees under roots_."""
    out = []
    for r in roots_:
        if not os.path.isdir(r):
            continue
        base = r.rstrip("/").count("/")
        for d, subs, files in os.walk(r):
            if any(inside(d, x) for x in skip):
                subs[:] = []
                continue
            if os.path.basename(d) == ".claude":
                out += [os.path.join(d, f) for f in ("settings.json", "settings.local.json") if f in files]
                subs[:] = []
                continue
            subs[:] = [x for x in subs if x not in PRUNE and x != ".git" and not os.path.islink(os.path.join(d, x))
                       and d.count("/") - base < 7]
    return sorted(set(out))


plan_extra, pending, fixes_report, mirror_report, gh_log_report = {}, {}, [], [], []
wt_report, wt_dropped = [], []
husky_report, env_report, envrc_report = [], [], []
secret_report = []
allow_report = []
guard_report = []
plant_report = []
golangci_dirs = []
ops_out = {}

if __name__ == "__main__":
    main()
