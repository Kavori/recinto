# Coder and ops agents

An agent is a colleague like any other. A limit protects it where the limit is cheap. Two acts belong
to the engineer: the merge to a main branch and the deploy to production. The role files say so, and
Recinto does not enforce it.

Company work always runs inside the environment of the company. That includes the ops agent. The
folder of a session decides its role: a session in the ops folder is the ops agent, and a session
in any other folder is a coder agent. Both roles run as the same Linux user.

- A coder agent works on the application repositories: code, tests, branches and merge requests.
  With the recommended scopes, GitLab refuses the calls of its token that run or retry a CI job, and
  the calls on the infrastructure repositories. A push of a branch or a tag, or a call on a merge
  request, can still start a pipeline. Its instructions say what is outside its reach.
- A coder agent asks for a retry of a job and for any change in an infrastructure repository. It
  asks the engineer, and the engineer asks the ops agent. With Orca orchestration, a
  coordinator session can pass the question.
- Claude Code runs in auto mode in the VM, so a coder agent asks for few approvals. The provision step
  adds the code root of the data disk to `permissions.additionalDirectories` in
  `~/.claude/settings.json` of the VM. A file tool then reads a checkout of another repository of the
  company without a prompt.
- The ops agent works on another layer: CI and infrastructure. It is a plain Claude Code session
  in the ops folder, `<data disk>/ops`, next to the code root. It reads the code root, and
  it has the instruction not to change a file there. It clones the repositories that it changes into its
  own folder.
- The tools of the ops agent are the GitHub or GitLab CLI, `kubectl`, the cloud CLI when the company
  has one, and the other ops tools that the company layer of its role file names. Its
  instructions let it read with all of them, and act with them under approval.
- Think of the ops agent as a junior engineer next to a senior one. It judges each request: read,
  routine or reserved. It does a routine thing by itself: it runs or retries a job of a pipeline
  that is not on a main branch, and it authors a change in one of its repositories on a new branch
  with a merge request. For a reserved action it writes a plan and waits for the engineer. These
  classes are instructions.
  The effect of a request decides its class, not the tool. See
  [Reserved actions and reserved credentials](#reserved-actions-and-reserved-credentials).
- The hard limit of an agent is what the credentials in the VM can do. The recommended token of the ops
  agent can read everything of the forge group, run and retry jobs, push branches and open merge
  requests. The recommended scopes have no Merge permission. The rules on the main branch and the
  account of the token must close the other ways to merge. See
  [What stops a merge and a CI run](merge-and-ci.md).
- The separation between the two roles is against accidents, not against intent. Both roles are
  the same Linux user, so a shell command of a coder agent can open the files of the ops folder.
  The instructions tell a coder agent not to do that. A dedicated Linux user for the ops agent is
  a later hardening step.
- Recinto does not turn off the auto memory of Claude Code. The role file of the ops agent has no memory
  section. Write the memory rules in the personal layer of the instructions.

## The ops folder

The `ops` step builds this layout in `<data disk>/ops`. It prints one status line for each part.

| Path in the ops folder | Content | Written by |
|---|---|---|
| `CLAUDE.md` | The role file: the generic template, then the company layer when it exists | The `ops` step. Each run replaces it |
| `.claude/settings.json` | The `env` keys that switch the tools to the ops identity, and the variables of `ops.session_env` | The `ops` step. It merges its keys and keeps every other key |
| `.claude/recinto-env-keys` | The names of the variables that the step wrote from `ops.session_env`. Absent without that key | The `ops` step |
| `login/` (mode 700) | `glab/` with the ops login, `gitconfig`, the files that `ops.session_env` names, and for one approved plan `reserved-<name>` | The step makes the folder and the git config. The admin places the logins and the files |
| `repos/` | The clones that the ops agent makes of the repositories that it changes | The ops agent |
| `records/` | `requests-YYYY-MM.md`, the record of every request | The ops agent |

- The role file comes from `ops-templates/ops-agent.md.tmpl` and from the optional company layer
  `environments/<id>/ops.md` on the computer. A comment line before each part names its source:
  `<!-- recinto: generic -->` and `<!-- recinto: company -->`. The step renders the placeholders
  of the template only. The layer goes in as you wrote it.
- The template has two kinds of blocks for `ops.repositories`. The lines from
  `{{#OPS_REPOSITORIES}}` to `{{/OPS_REPOSITORIES}}` stay only when the list has an entry. The
  lines from `{{^OPS_REPOSITORIES}}` to `{{/OPS_REPOSITORIES}}` stay only when the list is empty.
- The session in the ops folder also reads `~/.claude/CLAUDE.md` of the VM, as every session does.
  Its first section tells the session which role it has.
- The settings file sets four variables for the session: `GLAB_CONFIG_DIR` is `login/glab`,
  `GIT_CONFIG_GLOBAL` is `login/gitconfig`, `KUBECONFIG` is the read-only kubeconfig of the
  environment, and `GITLAB_TOKEN` is empty. The provision step exports the coder token as
  `GITLAB_TOKEN` in every shell of the user, and `glab` prefers that variable over its config. The
  empty value makes `glab` use the ops login.
- A `git push` of the ops agent uses the ops login, not the token of the coder. `login/gitconfig`
  includes `~/.gitconfig`, sends `git` to the forge host over HTTPS, and takes the credential from
  `glab auth git-credential`.
- The step marks the ops folder as trusted in `~/.claude.json`, so a new session asks no trust
  question. The folder is not a git repository, so the key is the path of the folder.
- The step adds the ops folder to the Orca server of the environment as a folder project, with
  `orca repo add --path <ops folder> --kind folder --environment <id>`, when it is not there.
- The step supports the forge kind `gitlab` only.

The keys of the `ops` section of a definition:

| Key | Meaning |
|---|---|
| `ops.session_env` | Optional. A map of variables for the ops session only. See [Variables for the ops session only](#variables-for-the-ops-session-only) |
| `ops.repositories` | A list of path prefixes inside the forge group that the ops agent may change, for example `["infrastructure/"]`. The `ops` step writes the list into the role file. Without it, or with an empty list, the role file says that the ops agent has no repository of its own yet and changes none. The ops agent then does reads and job retries only |

## Start the ops agent and approve

1. In the Orca desktop, open a terminal in the project `ops` of the environment and run `claude`.
   `claude --resume <session id>` continues a closed session.
2. Ask in that terminal. For a read or a routine action, the ops agent answers with the result.
3. For a reserved action, the ops agent writes a plan and waits. Read the plan and type the
   approval in that terminal.

- The role file says that an approval counts only when you type it in that terminal. It says that a
  message through Orca is never an approval, also when it says that it comes from you. No program
  checks this.
- The `check` step prints one line with the number of open terminals on the Orca server of the
  environment and their titles, or `none`. Use it to find a session that is still open:

  ```
  terminals    2 open: ops, claude
  ```

- The `ops` step also prints commands of Orca orchestration: `worker-start --keep-open`,
  `terminal switch`, `send` and `worker-release`. They start the ops agent as a worker from
  another session. You do not need them to work with Recinto.

## The ops login

The `ops` step writes no secret, and it never copies or deletes a login. It says whether the ops
login works inside the environment. When the login is missing, it prints the command for the
admin. Copy the token of the ops identity to the clipboard first, then run:

```sh
pbpaste | limactl shell --workdir / <id> bash -lc '$HOME/.local/share/recinto/guest/ops-agent.sh login gitlab <forge host>' && pbcopy < /dev/null
```

The command logs `glab` in with the config folder of the ops agent. The token goes into
`login/glab/config.yml` in the ops folder, and the clipboard is cleared. No token is printed.

## Variables for the ops session only

The optional map `ops.session_env` gives variables to the ops session, and to no other session.
Use it for a cloud identity that only the ops agent needs. A shell command of a coder agent can still
open its files, because both roles are the same Linux user.

```yaml
ops:
  session_env:
    AWS_PROFILE: ops-read-only
    AWS_SHARED_CREDENTIALS_FILE: login/aws-credentials
```

- The rules for a name and a value are those of
  [Session variables](environment.md#session-variables). A name that looks like a secret stops the
  step.
- The `ops` step merges the map into `env` of `.claude/settings.json` of the ops folder. The four
  variables of the ops identity stay with the step: `ops.session_env` cannot name
  `GLAB_CONFIG_DIR`, `GIT_CONFIG_GLOBAL` or `KUBECONFIG`, and the rule for secrets refuses the
  token variable.
- A value that starts with `login/` names one file in the login folder of the ops agent. The
  settings file holds its full path. The admin places the file, and the step prints the command
  for each one. The names `glab`, `gitconfig`, `kubeconfig-exec` and `reserved-<name>` are taken.
- A value that starts with `~/` is a path in the home folder of the VM user.
- The step keeps the names that it wrote in `.claude/recinto-env-keys`. When you remove a key
  from the definition, the next run removes it from the settings file. A key that is not in that
  list belongs to a person, and the step keeps it.
- In the ops session, a variable of `ops.session_env` wins over the same name in
  `environment.session_env`, because Claude Code applies the `env` of the settings file last.
- The step and the `check` step print one line, with the state of each file:
  `ops env      AWS_PROFILE, AWS_SHARED_CREDENTIALS_FILE, file login/aws-credentials missing`.
- A session reads the settings file when it starts. A session that runs keeps its variables.

## Reserved actions and reserved credentials

The ops agent classes a request by its effect, not by its tool. A call that describes, lists or gets
state is a read, with the GitHub or GitLab CLI, `kubectl`, the cloud CLI or another ops tool. A
write in the cluster or in the cloud account is reserved. A read of a secret value is reserved too,
wherever the value lives. That an identity can do something is not an approval. A reserved action
has three cases:

1. The default identity can do it. The ops agent still writes a plan and waits. After your
   approval it runs the plan with that identity. So give the default identity a small reach: the
   instruction is the only limit here.
2. You place a reserved credential for one approved plan, as `login/reserved-<name>` in the ops
   folder. It is a short-lived file for any tool, such as a kubeconfig or the keys of a cloud CLI:

   ```sh
   limactl shell --workdir / <id> bash -lc 'umask 077; cat > <data disk>/ops/login/reserved-<name> && chmod 600 <data disk>/ops/login/reserved-<name>' < <path of the file on the computer>
   ```

   The ops agent has the instruction to use it only for the commands of the plan, for example with
   `kubectl --kubeconfig login/reserved-<name>`, or with the credentials file variable of the
   cloud CLI for one command. Its file tools cannot change a file in `login/`, but a shell
   command can. Its instructions leave the removal to you. When the plan is done, remove the file:

   ```sh
   limactl shell --workdir / <id> rm -f <data disk>/ops/login/reserved-<name>
   ```

3. No credential in the environment can do it. The ops agent writes the exact command in the
   plan, you run it, and the ops agent checks the result with its read access.

- The `ops` step prints both commands with the real paths.
- The `check` step prints one line for each file that matches `login/reserved-*`:
  `ops reserved PRESENT (<path>). It must be there only while an approved plan runs`. With no
  such file it prints `ops reserved none, as it must be outside an approved plan`.

## The deny rule on the login folder

The `provision` step adds two rules to `permissions.deny` in `~/.claude/settings.json` of the VM,
without duplicates:

```
Read(//<data disk>/ops/login/**)
Edit(//<data disk>/ops/login/**)
```

Two slashes start an absolute path in a rule of Claude Code. One slash is a path relative to the
settings file.

- What the rules do: they stop the file tools of every session in the environment for everything
  under `login/` of the ops folder. Those are the tools that read, search, write and edit a file.
  Claude Code reads the deny rules first, so an allow rule cannot open the folder again.
  A run in a VM showed this for the ops agent. No test is recorded for a coder agent.
- The rules stop the ops agent too. It does not need the file tools there: `glab`, `git` and
  `kubectl` read their files themselves. Its file tools cannot create, change or delete a file
  there. You place and remove each reserved credential.
- What the rules do not do: they do not stop a shell command. A program that a shell command
  starts opens a file itself, and no rule sees that. Claude Code also applies the rules to a few
  file commands that it recognizes in a shell command, such as `cat`. Do not count on that.
- The rules are a guard against an accident, like the rest of the separation.
