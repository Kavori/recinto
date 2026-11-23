# Git, glab and repository rules in company sessions

Three things affect git work inside a company session:
- a session-wide git config, which is on by default;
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

## `allowed_commands` (opt-in)

```json
"allowed_commands": ["glab mr merge", "glab ci trigger"]
```
Each entry becomes `Bash(<cmd>)` and `Bash(<cmd> *)` in the company's `permissions.allow`.

**What an explicit allow does:**
- **Auto mode.** Allow, ask and deny rules resolve before the auto-mode classifier runs. Without an allow, the classifier blocks by default "merging a PR no human has approved" and "production deploys" (which a manual CI job can be). With the allow, these commands run with no prompt and no classifier review.
- **Deny rules.** An allow does nothing against a deny rule in any settings file, including a repository's committed `.claude/settings.json`. Deny always wins.

**Validation.** Entries must be lowercase subcommands of at least two words. Shells, command runners, `git`, `docker` and `kubectl` are refused, and so are tools listed in `denied_tools`.

**Risk.** Allowing a merge or a manual job trades the classifier check for speed. The real control is server-side: GitLab protected branches and environments, required approvals, and the token's permissions. A token without Merge Request: Merge cannot merge anyway (see [gitlab-tokens.md](gitlab-tokens.md)).

**Which glab command is which (glab 1.131):**
- `glab ci trigger <job-id|name>` plays a manual job.
- `glab job play` does not exist (`glab job` has only `artifact`).
- `glab ci run` creates a new pipeline. Allow it separately only if you mean to.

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
  - `.git/hooks`, `.git/config` and `.git/modules`;
  - `worktrees/<name>/config.worktree` for every linked worktree.

  Those paths would let a session plant a hook or a `core.hooksPath` that runs later outside the sandbox.
- It warns about an absolute `core.hooksPath`. Make sure the sandbox can't write that folder.

**Tradeoff.** Any session of that company can rewrite refs and objects of all of that company's repositories. That covers deleting local branches, moving another worktree's HEAD or index, and `git gc`. It cannot write other companies' repositories, and it cannot push without the token and server-side checks. Re-run `install.sh` after cloning a repository or adding a worktree, because paths are listed explicitly rather than with globs.

## Repository rules this template cannot change

A repository's committed `.claude/settings.json` loads in every session started in it. Two consequences:
- **Deny rules there win.** For example, `Bash(glab mr merge*)` is refused with "Permission to use Bash with command ... has been denied" whatever the company settings allow.
- **`Edit(...)`/`Write(...)` deny rules become sandbox write denies, for shell commands too.**
  For example, Crisol's `Edit(**/docs/ai/features/*/state.json)` stops `crisol-state` (a Bash
  script, the sanctioned writer) from writing `state.json`. Remove such rules in the repository
  and keep the restriction in a PreToolUse hook on Edit/Write instead (Crisol's
  `guard-artifacts.sh` already does this).

The baseline `Edit(//**/.claude/settings*.json)`, `.envrc` and `.husky/**` denies work the same
way. They are write denies everywhere, so extracting an archive of a repository that contains
`.claude/settings.json` into the scratchpad fails. Use `git clone` or `git worktree add` instead.
