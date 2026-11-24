# Git, glab and repository rules in company sessions

What affects git and CI work inside a company session:
- a session-wide git config (default);
- merge denies for every session (default);
- the ci-guard hook with a per-company `ci_jobs` policy (default: always prompt);
- two per-company opt-ins in `companies.json`, `allowed_commands` and `repo_git_write`;
- rules committed in the repositories themselves, which this template cannot override.

## Session git config (default)

The `~/.gitconfig` `includeIf "gitdir:<company folder>/"` blocks only apply to repos inside the
company folders. A clone into the session scratchpad or `$TMPDIR` (`/private/tmp/claude-<uid>/...`)
gets neither the HTTPS rewrite nor the token helper. It then fails with `could not read Username
... terminal prompts disabled`.

To fix this, the launcher starts each company session with:
```
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=include.path GIT_CONFIG_VALUE_0=~/.config/git/company/<co>.gitconfig
```
Details:
- It needs git 2.31 or later.
- It is set with `local -x`, so only that `claude` process and its children get it.
- It is skipped if `GIT_CONFIG_COUNT` is already set.
- `claude-investigate` unsets it.

Tokens still never cross companies:
- Each company's gitconfig rewrites and adds a helper only for its own org URLs.
- The session holds only its own company's token variables.
- A clone of another company's org stays on SSH, and SSH keys are not readable in the sandbox.

A global `includeIf` on the temp folder would not work, because that folder is shared by every company.

## Merges: denied in every session (default)

The baseline user settings deny `Bash(glab mr merge*)` and `Bash(gh pr merge*)` for every
session, company or not. Merges happen outside Claude Code: by a person, or by a bot through the
GitLab/GitHub connectors after a person approves. A deny rule wins in every permission mode and
over any hook. `install.sh` also removes existing merge allow rules from `~/.claude/settings.json`.

## CI jobs: `ci_jobs` and the ci-guard hook (default on)

Permission rules can't depend on which repository a command targets, so a second PreToolUse
hook decides: `ci-guard.py` (matcher `Bash`, `onFailure: "block"`, policy in `company-map.json`).

```json
"ci_jobs": {"no_prompt_repos": ["apps/*", "repos/backend/*"],
            "prompt_repos":    ["infra/*", "*gitops*", "*opentofu*"]}
```

**Commands covered:**
- glab: `glab ci|pipeline trigger|run|retry|run-trig|cancel|delete`, `glab job play|retry|cancel`.
- gh: `gh workflow run`, `gh run rerun|cancel|delete`.
- `gh api` / `glab api` calls that are not plain GETs (`-X`/`--method` other than GET, `-f`/`-F`/`--field`/`--raw-field`/`--input` without `-X GET`, `graphql`, or a `$` outside double quotes in the call) always ask.

**Which repository:**
- **Target:** `-R/--repo` (or `$GITLAB_REPO`/`$GL_REPO`/`$GH_REPO`), else the working folder after leading `cd <dir> &&` steps.
- **Worktrees** count as their main repository.
- **Matched against:** the path relative to the company root and each remote path (`group/sub/repo`).
- **Patterns** are shell globs, and `*` also matches `/`.

**Decision:**

| Case | Result |
|---|---|
| matches `prompt_repos` | **ask**, always |
| matches `no_prompt_repos`, verb `trigger` | **allow**: plays the manual job with no prompt |
| matches `no_prompt_repos`, other verbs (`run`, `retry`, …) | no opinion: normal permission flow, never auto-allowed |
| anything else: unlisted or unknown repository, a repository of another company, pipes, `;`, `$( )`, env prefixes, unreadable policy, hook error | **ask** |

**Commands that start no CI work** (no opinion, so the normal permission flow and sandbox auto-allow apply):
when every glab/gh call found anywhere in the command, including loop bodies, quoted strings, `$( )`
and literal `sh -c '...'` scripts, is a known read with a literal subcommand:
`gh pr list|view|status|checks|diff`, `gh run list|view|watch`, `gh repo view`, `gh issue list|view|status`,
`gh workflow list|view`, `gh release list|view`, `gh status`, `gh auth status`,
`glab mr list|view|diff`, `glab ci list|view|status|get|trace`, `glab pipeline list|status|get`,
`glab issue list|view`, `glab repo view`, `glab auth status`, `glab job trace|view`, and plain-GET
`gh api`/`glab api` reads. Redirects (`> file`, `2>&1`, `< file`), pipes (`| grep`, `| jq`) and variables
or `$( )` used as arguments (`gh run view "$id" --log-failed`) are fine. It still asks when the command uses
`eval`, backticks, `sh -c` with a variable, a `$VAR` or `$( )` as a command that could start CI work
(no arguments, or gh/glab, `gh workflow`, `glab ci` ... in its place would make a CI verb or a non-GET
api call), glab/gh handed to another program (`xargs`, `env`, `find -exec`, ...), interpreter code that
mentions glab/gh (`python -c`, `node -e`, `perl -e`, `awk`, ...), a variable as the glab/gh subcommand
(`gh $SUB view`), or any other glab/gh call.
The hook loads the company map from its first argument, then `COMPANY_ISOLATION_MAP`, then
`~/.claude/company-map.json` and `~/.config/company-isolation/company-map.json`. A missing map asks
with "company map path missing", not a hook error.

A `$VAR` command word that can't be CI work does not prompt: `$B/tool ...` (judged by its last path
part), a `$B` set to a literal earlier in the same command, or `$GH run view 1` (a read whatever it
holds). A literal `sh -c '...'` / `bash -c "..."` script is classified like any other command, so
`sh -c 'gh pr list -R $REPO'` does not prompt; it still asks when the script itself is a variable
(`sh -c "$CMD"`) or starts CI work. Heredoc bodies are data: a shell, `eval`, `xargs`, `ssh` or `source` reading a heredoc that
mentions glab/gh asks; an interpreter (`python3 - <<EOF`, `node <<EOF` ...) asks only when that body
can also start a process (`subprocess`, `os.system`, `child_process`, `system(`, backticks ...), so a
script that writes HTML or docs naming `gh pr create` runs without a prompt.

**Why this design:**
- **Prompting is the default.** A new repository, typically a new infra repo, prompts until someone lists it as safe. `prompt_repos` always wins, so a broad `no_prompt_repos` glob can't cover infra by accident. A bare `*` in `no_prompt_repos` is refused.
- **No allow rule.** These commands are not in any `Bash(...)` allow rule; the hook's own `"allow"` is what skips the prompt. If the hook is missing, nothing is auto-allowed. If it fails, `onFailure: "block"` blocks the call.
- **Rules still win.** Deny and ask rules are evaluated whatever the hook returns. In auto mode, a hook `"ask"` goes to the permission prompt and the classifier does not decide it. With several hooks, `deny > defer > ask > allow`.
- **`allowed_commands` can't bypass the hook.** It refuses merges and every CI command above, including prefixes such as `glab ci` or `glab mr`.

**Known limit:** the hook reads the command text. CI work started another way, for example `glab api -X POST .../jobs/<id>/play`, is not recognised. It goes through the normal permission flow and the auto-mode classifier.

## `allowed_commands` (opt-in)

```json
"allowed_commands": ["glab mr checkout"]
```
Each entry becomes `Bash(<cmd>)` and `Bash(<cmd> *)` in the company's `permissions.allow`.

**What an explicit allow does:**
- **Auto mode.** It resolves before the auto-mode classifier.
- **Deny rules.** It does nothing against a deny rule in any settings file, including a repository's committed `.claude/settings.json`.

**Validation:**
- Entries must be lowercase subcommands of at least two words.
- These are refused:
  - shells, command runners, `git`, `docker` and `kubectl`;
  - tools in `denied_tools`;
  - merges and CI commands (see above).

## `repo_git_write` (opt-in)

A linked worktree keeps its objects, refs and `worktrees/<name>` state in the main repository's
`.git`, which sits outside the session folder. Running `git -C ../other-repo fetch` writes another
repository's `.git`. In the sandbox, both fail with errors like
`cannot open '.git/FETCH_HEAD': Operation not permitted`.

With `"repo_git_write": true`, `install.sh` scans the company's folders (it always passes `--scan`).
- It finds every main repository: a `.git` folder, not the `.git` file of a worktree.
- It skips nested companies, `node_modules`, `vendor` and similar folders.
- It adds each repository's `.git` to the company's sandbox `allowWrite`.
- It keeps these in `denyWrite`, which wins over `allowWrite`:
  - `.git/hooks`, `.git/config`, `.git/config.worktree` and `.git/modules`;
  - `worktrees/<name>/config.worktree` for every linked worktree.

  Those paths would let a session plant a hook or a `core.hooksPath` that runs later outside the sandbox.
  `.git/config.worktree` matters in repositories with `extensions.worktreeConfig` on.
- The sandbox only covers Bash. The Edit and Write tools get permission rules for the same paths in
  every company: `Edit(**/.git/hooks/**)`, `Edit(**/.git/config)`, `Edit(**/.git/config.worktree)`,
  `Edit(**/.git/modules/**)`, `Edit(**/.git/worktrees/*/config.worktree)`, and the same with `//**/`
  (absolute paths, which covers a linked worktree's gitdir in the main repository). Only `Edit(...)` is
  used: `Write(...)` deny rules never match (Claude Code 2.1.330 warns "use Edit"), and Edit rules also
  stop the Write tool. `tests/claude-edit-deny-probe.sh` checks this with Claude Code's own matcher.
- The scan warns about SSH remotes of orgs that are not in the company's `git` orgs. `~/.ssh` is not
  readable in sessions, so those fetches fail there.
- An absolute `core.hooksPath` that points inside any company folder is added to `denyWrite`, both
  as written and in the company folder's own case (macOS file systems ignore case, so
  `~/work/ACME/old/.git/hooks` is the same folder as `~/work/acme/old/.git/hooks`). An absolute
  `core.hooksPath` outside every company folder only gets a warning: make sure the sandbox can't write it.

**Tradeoff.** Any session of that company can rewrite refs and objects of all of that company's repositories. That covers deleting local branches, moving another worktree's HEAD or index, and `git gc`. It cannot write other companies' repositories, and it cannot push without the token and server-side checks. Re-run `install.sh` after cloning a repository or adding a worktree, because paths are listed explicitly rather than with globs.

## Hand-built installs: `scripts/session-fixes.py`

Some machines were set up by hand before `install.sh` existed, with the company map, the company
settings and the launcher under `~/.claude`. `scripts/session-fixes.py` brings those up to the
same git and CI rules, for every company in `~/.claude/company-map.json` (or `--company <co>`).

```
python3 scripts/session-fixes.py --ci-policy ci-policy.json            # dry run: checks and every diff
APPLY=1 python3 scripts/session-fixes.py --ci-policy ci-policy.json    # apply; prints the rollback id
APPLY=1 python3 scripts/session-fixes.py rollback <ts>                 # restore (dry run without APPLY=1)
```

What it changes, and nothing else:
- `~/.claude/settings.json`: the merge denies, no merge allow rules, the ci-guard hook (`onFailure: block`).
- `~/.claude/hooks/ci-guard.py`: installed or updated from `lib/ci-guard.py`.
- `~/.claude/company-map.json`: `ci_jobs` from `--ci-policy`, only for companies that have none yet.
  Companies without a policy keep the default: ci-guard asks for every CI command.
- each company's settings: the `repo_git_write` rules above (enumerated `.git` paths), and merge allow rules removed.
- `~/.claude/company-launch.zsh`: the session git config block, `GH_CONFIG_DIR=~/.cache/gh-company/<co>`
  and `CLAUDE_COMPANY=<co>`, each added once.
- `~/.cache/gh-company/<co>/config.yml`: seeded when missing (no tokens; gh reads `GH_TOKEN` from the
  env). The folder is added to the company's `allowWrite`, because `~/.config/gh` is denied in the sandbox.
- each company's `permissions.deny`: the `.git` Edit denies below, dead `Write(...)` denies converted to
  `Edit(...)`, and `Write(...)` denies committed in the company's repositories mirrored as
  `Edit(**/<path>)` (except `state.json` rules). Repository files are not changed.
- `--preamble-hook` (default `~/.claude/hooks/memory-preamble.sh`): a SessionStart hook that injects a
  personal memory preamble gets a gate. Company sessions other than `personal` (from `CLAUDE_COMPANY`, or
  `CLAUDE_COMPANY_SETTINGS` set by the company `.envrc`) skip it, or run `memory-preamble-<co>.sh` when
  that exists. Unwrapped and personal sessions keep the preamble.
- `--https-orgs FILE` (`{"<co>": {"github.com": ["Org"]}}`): SSH remotes of those orgs switch to HTTPS with
  the company token inside Claude sessions only. The insteadOf rules (both SSH forms) and a credential
  helper that reads the token variable go to `~/.config/git/company/<co>.session.gitconfig`, which the
  launcher adds as one more `GIT_CONFIG_COUNT` entry after the company gitconfig. `~/.gitconfig`
  includes only `<co>.gitconfig` (includeIf by folder), so git outside sessions keeps using SSH, and
  `<co>.gitconfig` is not changed. It is added only when `~/.company-env/<co>/` already has the token file, the
  `.envrc` exports the variable, the sandbox allows the host, and no other company's gitconfig claims the
  org. Otherwise the dry run lists it as pending and the remote stays on SSH (`~/.ssh` stays denied).
  The dry run lists every company's SSH remotes with their status.
- `--company-bin DIR`: files in `DIR/<co>/` are installed in `~/.claude/company-bin/<co>/` (mode 755), the
  launcher puts that folder first on `PATH` for the company's sessions, and every company gets an
  `Edit(~/.claude/company-bin/**)` deny. Sessions can run the tools but not change them.
- `--envrc-exports FILE` (`{"<co>": [["VAR", "file"]]}`): the company `.envrc` exports `VAR` from
  `~/.company-env/<co>/<file>` only when the file exists. A changed `.envrc` is re-approved with
  `direnv allow`, also on rollback.
- `--orca-runtime-read` (off by default): the Orca runtime file becomes readable in every company's
  sandbox (an `allowRead` for that one file, write and Edit denied; the rest of the folder stays
  denied). The user-level `Read(...)` deny for the folder is not changed, so the Read tool stays
  blocked; Bash can read it. The file holds the runtime's auth token, and the Orca CLI also needs
  the runtime socket or its local websocket, which stay closed.

- `--gh-actions-logs`: every company whose sandbox allows `github.com` also allows
  `results-receiver.actions.githubusercontent.com`, where `api.github.com` redirects `gh run view --log`,
  `--log-failed` and `--job <id> --log`. Job logs fetched with `gh api .../jobs/<id>/logs` redirect to
  `*.blob.core.windows.net`, which stays closed.

- `--worktree-git`: session-only git defaults in the launcher (`GIT_CONFIG_COUNT`):
  `branch.autoSetupMerge=false` and `push.default=current`. With `.git/config` read-only, git can't
  record an upstream, so `git worktree add -b x origin/y` (exit 255) and `git checkout -b x origin/y`
  used to fail. Now they create the branch without one, and `git push` pushes it under the same name.
  `git push -u` still pushes and exits 0. It only warns that it can't record the upstream.
  `git branch -u` and `--track` still fail. Use `git pull origin <branch>` for pulls.
  The per-worktree `.git/worktrees/<n>/config.worktree` denyWrite is kept only in repositories
  with `extensions.worktreeConfig` on. Without that setting git never reads those files, and a
  session can't turn it on because extensions are read only from the locked `.git/config`. Stale
  entries are removed, since they blocked `git worktree prune` and re-adding that name. The Edit
  denies and `.git/config`, `.git/hooks`, `.git/modules` and `.git/config.worktree` stay as they are.

- `--husky-scope`: `.husky` (git hooks that run outside the sandbox) is denied at repository roots
  only. The user-level `Edit(//**/.husky/**)` also matched `node_modules/**/.husky`, so `pnpm install`
  failed with EPERM. Each company gets `Edit(//<checkout>/.husky/**)` for its main checkouts and
  `Edit(//<folder>/*/.husky/**)` for each folder that holds linked worktrees, so a new worktree in a
  known folder is covered without a re-run. Re-run after cloning a repository elsewhere.
  `lib/generate.py` writes the same rules for `install.sh` (with `--scan`).

- `--env-templates`: the company `Edit(**/.env.*)` / `Edit(**/.env*)` wildcard denies (they blocked
  `.env.example`) become one explicit list, the same in every company: `.env`, `.env.local`,
  `.env.*.local`, `.env.production`, `.env.prod`, `.env.development`, `.env.dev`, `.env.staging`,
  `.env.stage`, `.env.test`, `.env.qa`, `.env.preview`, `.env.ci`, `.env.keys`, `.env.vault`.
  `.env.example`, `*.example` and `*.sample` are writable. The dry run lists `Read(./.env.*)` /
  `Edit(./.env.*)` rules committed in repositories (the Crisol scaffold template adds them): those
  still block `.env.example` in that repository, including `git status` with EPERM, and need a fix
  in the repository (repository files are never changed).

- `--nested-envrc`: direnv loads only the nearest `.envrc`, so a `.envrc` inside a company folder that
  lacks the company exports gave sessions started below it no company settings. Each such file gets
  the missing `CLAUDE_COMPANY_SETTINGS` / `GH_CONFIG_DIR` / `GLAB_CONFIG_DIR` export lines of the
  company `.envrc` appended (its own lines are kept, then `direnv allow`, also on rollback). Files
  that use `source_up`, files under `node_modules` and similar, and files committed in a repository
  are reported, not changed. A file that points `CLAUDE_COMPANY_SETTINGS` at another company is a
  warning. No `.envrc` is ever deleted.

**Built-in Claude Code sandbox limits (same in every company, not set by these settings):**
- No writes under `.claude/skills`, `.claude/agents` or `.claude/commands` in the project, and
  `allowWrite` can't open them. A write-mode `crisol-sync` must run outside the sandbox: use the
  `crisol-sync` helper (`--crisol-helpers`). The same applies to `lessons.md` and other files kept under
  `.claude/skills`.
- `diff -`, `diff /dev/fd/0` and `diff <(...)` fail with "Operation not permitted" even with no rules.
  Use `git diff --no-index -- - FILE`, `cmp - FILE`, or write to `$TMPDIR` and diff two files.
- `excludedCommands` matches the whole command only. `cd DIR && orca-session ...`, `;`, pipes,
  redirects (`2>&1` too), env prefixes and `$(...)` keep the helper in the sandbox, where it can't
  read the Orca runtime and says so. Run it by its full path as its own Bash call and pass folders
  as arguments.
- A new entry under `.git/worktrees/` can't be created once the repository has a worktree, so
  `git worktree add` fails there with "could not create directory of .git/worktrees/<n>".
  Use `orca-session create` (it runs outside the sandbox, own company only, and asks each time),
  or add the worktree outside the session. `git worktree prune` works.
- Crisol `state.json` denies committed in a repository's `.claude/settings.json` also become
  sandbox denies, so `crisol-state` can't write. Remove them in the repository. Crisol's
  `guard-artifacts.sh` hook still blocks direct Edit/Write of `state.json`.

- `--crisol-helpers`: installs `lib/crisol-sync.in` and `lib/branch-upstream.in` for every company; see below.
  `--crisol-templates` and `--git-bin` (default `/usr/bin/git`) are written into each copy.

- `--orca-helper`: installs `lib/orca-session.in` as `~/.claude/company-bin/<co>/orca-session` (mode 555)
  for every company; see below. `--helper-python` (default `/usr/bin/python3`) and `--orca-cli`
  (default `/Applications/Orca.app/Contents/Resources/bin/orca`) are written into each copy.

### Orca worktrees and sessions: `lib/orca-session.in`

Company sessions can't read the Orca folder (it holds the runtime's auth token) and can't reach its
socket, so they can't drive Orca. `orca-session` gives them three fixed actions for their own
company only:

```
orca-session list [REPO]
orca-session create REPO NAME [--base REF] [--brief TEXT | --brief-file FILE]
orca-session open WORKTREE [--brief TEXT | --brief-file FILE]
```

- REPO must be a git repository registered in Orca, WORKTREE one of its worktrees, FILE a text file,
  all inside the company's own folders after resolving symlinks (longest root wins, so a parent
  company can't reach a nested one). The repository's Orca worktree base folder must be inside the
  company too, and a path Orca reports outside it is flagged.
- `create` runs `orca worktree create --name=... --repo=path:... --no-parent --setup=skip`; with a brief
  it adds `--agent=claude --surface=terminal --prompt=<brief>`. `open` runs
  `orca agent launch --agent=claude --surface=terminal --worktree=path:... [--prompt=...]`. Values are
  passed as `--flag=value`, so a brief can't inject flags. No other Orca command, flag or option.
- The Orca CLI runs with a fixed environment (HOME, USER, LOGNAME, PATH, LANG; no `ORCA_*`,
  `NODE_OPTIONS` or tokens) from `/`. The helper reads the runtime file only to redact the token
  from anything it prints.
- It refuses to run unless `CLAUDE_COMPANY` (set by the launcher) is its own company.

**How it gets past the sandbox.** Each company's settings list the helper's absolute path in
`sandbox.excludedCommands`. On Claude Code 2.1.330 that runs exactly `<path>` and `<path> <args>` outside
the sandbox; checked on macOS: the bare name, compound commands (`&&`, `;`, `|`), redirects, `$( )`,
backticks and env prefixes all stay sandboxed. Other companies don't list the path, so another
company's helper runs sandboxed and fails. An `ask` rule for the path and for the bare name makes
Claude ask before every run (ask beats allow, and "don't ask again" can't skip it). Sessions can't
change the helper: `~/.claude/company-bin` is in the sandbox `denyWrite` and has an `Edit(...)` deny.
Tests: `tests/test-session-fixes.sh` (fake Orca CLI).

### Crisol sync and branch upstreams: `lib/crisol-sync.in`, `lib/branch-upstream.in`

`--crisol-helpers` installs two narrow helpers for every company, set up like `orca-session`:
`~/.claude/company-bin/<co>/crisol-sync` and `.../branch-upstream`, mode 555, only their exact
paths in `sandbox.excludedCommands`, ask rules for the path and the bare name (Claude asks before
every run, `bypassPermissions` too), denyWrite + Edit deny on `~/.claude/company-bin`. Both refuse a
repository or worktree outside the session's own company (`CLAUDE_COMPANY`, realpath), and the
company guard hook already blocks such paths in the command.

`crisol-sync [REPO] [--write [--force]] [--json] [--source DIR]`
- `--check` by default; writing needs `--write`; `--force` only with `--write`. Never commits, never runs git.
- Runs the installed Crisol copy, `~/.claude/skills/crisol-bootstrap/templates/crisol-feat/bin/crisol-sync`
  (`--crisol-templates`), with `python3 -I -B` and a fixed environment, never the repository's copy (a
  session can change repository files; it reports whether the repository's copy matches). That
  templates folder gets denyWrite + Edit deny in every company, and the helper refuses it when it is
  a symlink or group/other writable.
- `--source` must be inside the templates folder. Symlinked or hard-linked targets under
  `.claude/skills/crisol-feat` and `.claude/agents` (and symlinks on the way there) are refused.
- Needed because `.claude/skills` is a built-in sandbox write deny: write mode can't run in a session otherwise.

`branch-upstream [--repo REPO] [--dry-run] BRANCH`
- Sets only `branch.<b>.remote=origin` and `branch.<b>.merge=refs/heads/<b>`, with `git config --file`
  on the repository's common config (from a worktree too), and prints before and after. `--dry-run`
  writes nothing.
- Refuses names that fail `git check-ref-format --branch`, `HEAD`, `@{...}`, branches that don't exist
  locally, repositories without `origin`, any other remote, key or option. Checks that nothing else in
  the config changed. git runs with no system or global config and never reads the repository's
  config except through `--file`.
- `.git/config` stays read-only for sessions; `hooksPath`, `fsmonitor`, `sshCommand` and credential
  settings are never touched.

Both detect a sandboxed run (`cd DIR && ...`, pipes, `;`) and say to run them alone by full path.
Claude Code reads `sandbox.excludedCommands` and the ask rules only when a session starts. A session
started before a helper was installed runs it inside the sandbox (no prompt, auto mode allows it), so
write mode fails with "so this ran inside the sandbox": the message now says to start a new session.
Restart company sessions after every apply.

`git worktree add` from a session fails with "could not create directory of '.git/worktrees/<n>':
Operation not permitted" once a repository has a worktree: Claude Code's built-in sandbox protection
of existing `.git/worktrees` entries, not a company rule. Use `orca-session create REPO NAME` for
repositories registered in Orca, or create the worktree outside the session.

### Bitbucket pipelines: `lib/bb-pipelines`

A read-only Pipelines viewer for sessions: `bb-pipelines <repo> [n]`, `bb-pipelines <repo> steps <build>`,
`bb-pipelines <repo> log <build> [step]`. It sends GET requests only (options are refused), passes the
credentials to curl on a file descriptor rather than the command line, and does not forward them on
redirects. It needs `BITBUCKET_EMAIL` (Atlassian account email) and `BITBUCKET_TOKEN` (an API token
with `read:repository:bitbucket` and `read:pipeline:bitbucket`), and the sandbox must allow
`api.bitbucket.org`. Set `DEFAULT_WORKSPACE` in the installed copy (or export `BITBUCKET_WORKSPACE`)
and install it with `--company-bin`:

```
mkdir -p company-bin/<co> && sed 's/^DEFAULT_WORKSPACE=.*/DEFAULT_WORKSPACE="<workspace>"/' lib/bb-pipelines > company-bin/<co>/bb-pipelines
echo '{"<co>": [["BITBUCKET_EMAIL", "bitbucket-user"], ["BITBUCKET_USERNAME", "bitbucket-username"]]}' > exports.json
python3 scripts/session-fixes.py --company-bin company-bin --envrc-exports exports.json   # dry run first
```

The policy file has the same shape as `ci_jobs`:
`{"<co>": {"no_prompt_repos": ["apps/*"], "prompt_repos": ["*infra*", "*gitops*"]}}`.
`"*"` in `no_prompt_repos` is refused.

Checks and warnings in the dry run:
- each company's git hosts, whether its gitconfig has a credential helper (a company without one
  gets a no-op include), and whether a `Bash(aws*)` deny is in place;
- absolute `core.hooksPath` and `include.path` values in each repository's config files;
- repository-level deny rules for merges, CI or `state.json` (reported, never changed).

Each changed file is backed up as `<file>.bak-sessfix-<ts>` and listed in
`~/.claude/session-fixes/<ts>.json`, which `rollback <ts>` reads. A second run reports 0 changes.
Re-run it after cloning a repository or adding a worktree, then restart the company's sessions.
Tests: `tests/test-session-fixes.sh`.

### Round 12: repository allow lists in the company settings

Flag: `--company-allows FILE`; see `examples/company-allows.example.json`. Run it together with removing
the `permissions` blocks from the committed `.claude/settings.json` files. A repository's deny rules
override the company template, and its allow rules applied to that one repository only.

- The rules apply in every session of that company. Only the company's own list is used, and
  bare `Read`/`Glob`/`Grep` are narrowed to the company's own folders.
- Refused rules stop the run before anything is written (see CHANGELOG, round 12).
- Deny and ask rules win over allow. The report lists the allows they shadow.
- `--guard-denies` (with `--guard-skip CO`) adds company Bash denies for recursive force `rm` (all
  flag orders) and `git reset --hard`. These are the guardrails the repos' permissions blocks had.

### Round 11: secret files, pnpm locks, watchman, Crisol artifacts, husky in worktrees

Flags: `--env-reads --pnpm-locks --watchman-off --crisol-artifacts`, plus `--orca-helper` for the new
orca-session. Each is idempotent and rolls back with `rollback <ts>`; restart company sessions after
applying (sandbox rules, PATH and excludedCommands load at session start).

- **`--env-reads`: the secret-file denies live in the company settings.** Every company gets Read and
  Edit denies, at any depth, for the names that are never committed: `.env`, `.env.local`,
  `.env.*.local`, `.dev.vars`, `.dev.vars.local`, `.env.keys`, `firebase-adminsdk-*.json`,
  `serviceAccount*.json`, `AuthKey_*.p8`. Untracked secret-looking files found in a checkout or
  worktree (`.env.<x>`, `.dev.vars.<x>`, `local.yaml`/`local.yml`; template suffixes such as
  `.example`, `.sample`, `.template` excluded; `node_modules` and the other pruned folders skipped) get
  `Read(//<path>)` and `Edit(//<path>)`. Tracked files stay readable (`.env.example`, Expo's committed
  `.env.development`/`.env.production`, `.dev.vars.example`), so `git status`, lint-staged and
  `expo lint` work. Company wildcard denies never match `*.example`, `.env.development` or
  `.env.production`. A tracked file that matches the secret list is reported. With this in place a
  repository's own `permissions` block can go (see below). `lib/generate.py` writes the same static list.
- **`--pnpm-locks`: pnpm's process locks.** pnpm 11+ keeps them in `$XDG_RUNTIME_DIR` or `/tmp`
  (`pnpm-store-operation-locks-<uid>`, `pnpm-dir-locks-<uid>`, `pnpm-modules-swaps-<uid>`,
  `pnpm-verify-deps-install-locks-<uid>`); `/tmp` is not writable in the sandbox, so `pnpm install`,
  and `pnpm lint/test/typecheck` through `verifyDepsBeforeRun`, stopped on
  `ERR_PNPM_STORE_DIR_OPEN_OPERATION_LOCK`. The user `allowWrite` gets exactly those four folders
  (`/tmp` and `/private/tmp` spellings), created 0700 on apply. The store (`~/Library/pnpm`) was
  already writable; the `<pkg>_tmp_<pid>` folders pnpm writes inside `node_modules` are in the repo.
  Still blocked, by Claude Code's built-in protected paths (no setting opens them): packages that
  ship `.vscode/`, `.idea/`, `.claude/settings*.json`, `.mcp.json` or shell rc files (dockerode,
  resolve). Install those outside the session (Orca terminal or your shell), then lint/test inside.
- **`--watchman-off`: jest and metro without watchman.** A `watchman` stub (mode 555) in each
  company's `company-bin`, first on the session PATH, exits 1, so jest and metro use their own
  crawler (jest 29 treats it as not installed; jest 30 logs one "Retrying once with node crawler"
  warning). Watchman's state folder is not opened: the daemon runs outside the sandbox and its
  triggers run commands there. `jest --no-watchman` in scripts avoids the warning.
- **`--crisol-artifacts`: Crisol's subagent writes.** Edit allow rules for `docs/ai/features/**`,
  `docs/ai/records/**`, `docs/ai/debt/**` and `docs/ai/lessons-index.md`, so background subagents
  (analyzer `analysis-N.md`, curator `lessons.md` and records) need no prompt they can't show. No
  sandbox path changes (these are inside the repository); `state.json` and evidence stay with
  Crisol's guard hook, and no state.json deny is added. `.claude/skills/crisol-feat/local/lessons.md`
  stays a built-in protected path (crisol-sync --write or a human).
- **husky in worktrees (orca-session).** `husky` can't install in a session: it runs
  `git config core.hooksPath .husky/_` (".git/config: could not lock config file") and `.husky` is
  write-denied anyway. Hooks in a linked worktree need the generated `.husky/_` there. `orca-session
  create` now copies the main checkout's `.husky/_` (regular files only, nothing overwritten, no git
  config written) into the new worktree when `core.hooksPath` is `.husky/_` or `.husky`; `orca-session
  hooks WORKTREE` does it for an existing worktree. The main checkout's `.husky/**` is write-denied to
  sessions, so what is copied is what `npm install` generated outside them. If the main checkout has
  no `.husky/_`, run `npm install` there outside Claude sessions.

Round 13, still in `session-fixes.py` (and in `lib/generate.py` for a fresh install):

- **`--scope-guard-globs`: plant-file denies at company folders only.** The baseline used to deny
  `Edit(//**/.claude/settings*.json)` and `Edit(//**/.envrc)` everywhere. Those rules become sandbox
  write denies, so `pnpm install` failed with `ERR_PNPM_EPERM` when a dependency shipped
  `.claude/settings.local.json` (and the same class of failure hits the pnpm store and tmp). The
  flag still replaces those broad globs (they are not restored: PR #8 showed the `//**/` form
  works for Edit, which is the problem). The per-folder `Edit(...)` rules are limited to company
  folders, checkouts and worktrees, plus directories that actually contain those files. Vendored
  and cache trees (including `node_modules`, `.bun-cache`, `.git`, `dist`/`build`, the pnpm store
  and tmp) are never walked, and the added rule count is capped. A depth-3 walk of every
  subdirectory, as first shipped, added tens of thousands of user-settings rules (including
  thousands under `.bun-cache`). Claude Code's built-in protected paths for `.idea/` and
  `.vscode/` (including under `node_modules`, for example `ethereum-bloom-filters` shipping
  `.idea/*.iml`, or `dockerode` shipping `.vscode/launch.json`) cannot be overridden with
  `allowWrite`; install those packages outside the session, then lint and test inside.
- **`--golangci-cache`.** `golangci-lint` defaults to `~/Library/Caches/golangci-lint`, which the
  sandbox cannot write. Each company session gets `GOLANGCI_LINT_CACHE` at
  `~/.cache/company-isolation/<co>/golangci-lint`, that folder is created 0700, it is on the company
  `allowWrite` list, and the company launcher exports the variable with `local -x` (the same
  pattern as `CLAUDE_COMPANY` and `GH_CONFIG_DIR`). Company `.envrc` files are not edited.
  `lib/generate.py` writes the same path into `launch.zsh`, not the `.envrc` block.
- **Public env files stay readable.** Company Read/Edit denies never glob-match `*.example`,
  `.env.development` or `.env.production`. `--env-templates` no longer adds
  `Edit(**/.env.development)` or `Edit(**/.env.production)`, and leftover `Read(**/.env.*)` (or
  Edit/Write, or `//**/`) is stripped. An untracked `.env.production` can still get a per-path deny
  from `--env-reads`. If `git status` still prints EPERM on `.env.example`, the usual cause is a
  committed repository `Read(./.env.*)`, which the cleanup PRs remove; that is not a company-settings
  deny.


Round 14, still in `session-fixes.py` (Cryptospace only; not in `lib/generate.py`):

- **`--cryptospace-core-pytest`: backend/core pytest through a narrow unsandboxed wrapper.**
  Inside a Cryptospace Claude session, `just pytest` / `docker compose ... pytest` fails with
  `permission denied while trying to connect to the docker API at unix:///var/run/docker.sock`.
  A Docker socket is effectively host-root, because a container can mount the host filesystem,
  so the company settings must not set `sandbox.network.allowUnixSockets` (or
  `allowAllUnixSockets`) for `/var/run/docker.sock` or `~/.docker/run/docker.sock`. Excluding
  `docker *` or `just *` from the sandbox is also too wide: those commands then have no
  filesystem or network limits and can still `docker run -v /:/host`. This flag installs
  `lib/core-pytest.in` as `~/.claude/company-bin/cryptospace/core-pytest` (mode 555) and adds
  `sandbox.excludedCommands` only for that exact absolute path (and `path *`), with ask rules
  for the path and the bare name. Run it by that full path, as the whole Bash command, in its
  own Bash call. It runs only `docker compose --project-directory <core checkout or worktree>
  -f <generated compose> run --rm -T --no-deps django pytest` plus allowlisted pytest args.
  `--docker-bin` (default `/usr/local/bin/docker`) and `--git-bin` are baked in.
- **Worktree `.envs/.local`.** cookiecutter-django local env is gitignored
  (`.envs/.local/.django`, `.postgres`, `.web3`) and is not created by Orca worktree hooks
  (those copy husky only). The files often hold a mix of local compose defaults and real
  credentials, so they are not copied or symlinked into the worktree. The wrapper reads them
  from the main checkout through absolute `env_file` paths in a generated compose file under
  `~/.cache/company-isolation/cryptospace/core-pytest/` (mode 0700) and never prints values.
  Cryptospace company settings also get `Read(**/.envs/**)` and `Edit(**/.envs/**)` denies
  (the `--env-reads` name list does not cover cookiecutter `.envs/.local/*`). Create the
  files in the main checkout outside the session if they are missing. `--no-deps` does not
  start postgres; start the local stack outside the session if tests need it.

  ```
  python3 scripts/session-fixes.py --company cryptospace --cryptospace-core-pytest   # dry run
  APPLY=1 python3 scripts/session-fixes.py --company cryptospace --cryptospace-core-pytest
  APPLY=1 python3 scripts/session-fixes.py rollback <ts>
  ```

  Restart the Cryptospace Claude session after applying.

Tests: `tests/test-core-pytest.sh`, `tests/test-session-fixes.sh`.

Round 16, still in `session-fixes.py` (Cryptospace only; not in `lib/generate.py`):

- **`--cryptospace-core-just`: backend/core's DB-backed just recipes.** Same pattern as
  core-pytest: one helper, `~/.claude/company-bin/cryptospace/core-just` (mode 555), excluded
  from the sandbox only as that exact path, with an ask rule every time. Run it by its full path
  as the whole Bash command. It maps these commands, and only these, to one compose run each:

  | core-just                         | justfile recipe                      | container command |
  |-----------------------------------|--------------------------------------|-------------------|
  | `manage check`                    | `just manage check`                  | `python ./manage.py check` |
  | `manage makemigrations --check`   | `just manage "makemigrations --check"` | `python ./manage.py makemigrations --check --dry-run` |
  | `schema-v4`                       | `just schema-v4`                     | `python ./manage.py spectacular --urlconf config.api_v4_schema_urls --custom-settings config.schema_v4.SPECTACULAR_V4 --format openapi --validate --file docs/api/v4/openapi.yaml` |
  | `schema-v4-check`                 | `just schema-v4-check`               | schema-v4, then the openapi.yaml vs index compare |
  | `pytest [args]`                   | `just pytest`                        | `pytest [allowlisted args]` |

  Every run is `docker compose --project-directory <checkout> -f <generated> run --rm -T
  --no-deps django ...`. The generated compose declares `cardholder_network` as the external
  network `core_cardholder_network` (`--core-network`), the network of the core stack started
  with `just up` in the main checkout, so `postgres` and `redis` resolve to that stack. The
  helper checks the network and `cardholder_local_postgres` (`--core-postgres`) first and never
  starts its own. pytest-django creates its `test_<db>` database on that shared postgres, so
  two sessions should not run the DB suite at the same time.
- **Crisol evidence.** `core-just capture red T003 --feature <slug> -- pytest path/to/test.py`
  writes `docs/ai/features/<slug>/evidence/red/T003.txt` (crisol-capture's header plus
  `branch`, `head`, `captured_by`), the raw output under `evidence/raw/`, and a row in
  `evidence/captures.jsonl`. `verify` is an alias for the `gate` kind; `suite tests` writes
  `evidence/tests.txt`. Output is redacted before it is printed or written.

  ```
  python3 scripts/session-fixes.py --company cryptospace --cryptospace-core-just \
    --no-merge-deny --no-ci-hook --no-git-write --no-git-include --no-gh-dir --no-edit-deny --no-preamble-gate   # dry run
  APPLY=1 python3 scripts/session-fixes.py ...same flags...
  APPLY=1 python3 scripts/session-fixes.py rollback <ts>
  ```

  Restart the Cryptospace Claude session after applying (only while it is idle).

Tests: `tests/test-core-just.sh`, `tests/test-session-fixes.sh`.

## Repository rules this template cannot change

A repository's committed `.claude/settings.json` loads in every session started in it. Two consequences:
- **Deny rules there win.** A repository deny is refused with "Permission to use Bash with command ... has been denied", whatever the company settings allow. Crisol's `Bash(glab mr merge*)` is one example, and it matches the baseline deny anyway.
- **`Edit(...)`/`Write(...)` deny rules become sandbox write denies, for shell commands too.**
  For example, Crisol's `Edit(**/docs/ai/features/*/state.json)` stops `crisol-state` (a Bash
  script, the sanctioned writer) from writing `state.json`. Remove such rules in the repository
  and keep the restriction in a PreToolUse hook on Edit/Write instead (Crisol's
  `guard-artifacts.sh` already does this).
- **`Read(./.env.*)` / `Edit(./.env.*)` there become sandbox denies too**, and they match `.env.*`
  files at any depth in the repository, not only at its root. They block `.env.example`, and
  `git status` fails with "Operation not permitted" on such files. Deny the secret names instead (the list under
  `--env-templates`).
  When such files are tracked (`.env.example`, or committed public `.env.development`), `git status`
  and `git diff` print "Operation not permitted" for each, and lint-staged (the husky pre-commit) turns
  those lines into a bad pathspec and fails before any task runs. Replace `Read(./.env.*)` with
  `Read(./.env.local)` and `Read(./.env.*.local)` (keep `Read(./.env)` and the Edit/Write denies);
  tracked files are in git history anyway. The `--env-templates` dry run lists the tracked files each
  such rule hides. From round 11 (`--env-reads`) the company settings carry the secret denies, so the
  repository's whole `permissions` block can be removed (the `--env-reads` dry run lists each
  repository that still has one). Crisol's scaffold no longer writes one.
- **`expo lint` loads `.env` files** through `@expo/env`, which skips missing (ENOENT) and EACCES
  files but stops on the sandbox's EPERM, so it fails on the denied `.env`. Lint needs no env values:
  use `EXPO_NO_DOTENV=1 expo lint` in the repository's script. The dry run reports scripts without it.

The per-folder `Edit(.claude/settings*.json)` and `Edit(.envrc)` denies (and the per-repository
`.husky` denies) work the same way inside those folders. They are write denies there, so extracting
an archive of a repository that contains `.claude/settings.json` into a company folder fails. Use
`git clone` or `git worktree add` instead. The rules no longer apply under `node_modules`, `.bun-cache`, `.git`, other vendored or cache
trees, the pnpm store, or tmp.
