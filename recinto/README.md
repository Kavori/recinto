# Recinto

Recinto builds one isolated environment for each company: a Lima VM with its own data disk.
The code, the toolchains, the agent CLIs and an Orca server run inside that VM, and the Orca desktop on the Mac pairs with it.
A company definition in YAML, with no secrets, tells the commands what to build.

To set up a new company from nothing, follow the guide [Set up a Recinto environment for a new
company](docs/setup-a-company.md).

This folder holds the first Recinto commands. The rest of this repository is the old setup, which a
later phase replaces. The full plan is `docs/review/recinto.md` on the branch
`review/isolation-allow-vs-deny`.

## Layout

| Path | Contents |
|---|---|
| `bin/recinto-bootstrap` | Builds and maintains the environment of one company. Runs on the Mac |
| `bin/recinto-orca-sync` | Brings the Orca server of every running environment to the desktop version. Runs on the Mac |
| `guest/*.sh` | Scripts that the provision step copies into the VM. They run inside the VM |
| `guest/coder-agent.md` | The generic instructions of every session in an environment. The provision step builds `~/.claude/CLAUDE.md` in the VM from them and from two optional layers |
| `ops/ops-agent.md.tmpl` | The template of the role file of an ops agent. The `ops` step renders it for one company |
| `examples/company.yaml` | A neutral example of a company definition |
| `install.sh` | Copies `bin/`, `guest/` and `ops/` into the installed copy |

The scripts in `guest/`:

| Script | What it does |
|---|---|
| `provision.sh` | Installs the toolchains, the agent CLI, the agent policy, the user settings of Claude Code, the MCP servers, the credential wiring, the session variables and the Orca service |
| `node-versions.sh` | Installs `nvm`, the Node versions of the definition and their package managers. `provision.sh` runs it |
| `nvm-env.sh` | Loads `nvm` and the default Node version in a shell. The shell start files of the VM read it. Nothing runs it |
| `session-env.sh` | Writes the session variables of the definition as one block in `~/.profile`. `provision.sh` runs it |
| `claude-settings.sh` | Builds `~/.claude/settings.json`: the optional settings layers, then the keys that Recinto owns, and a default for the key `tui`. `provision.sh` runs it |
| `ops-agent.sh` | Sets up and checks the folder of the ops agent, and logs `glab` in for it. The `ops` step and the `check` step run it |
| `mcp-servers.sh` | Writes the MCP servers of the definition to `/etc/claude-code/managed-mcp.json`. `provision.sh` runs it. `mcp-servers.sh render` prints the JSON and changes nothing |
| `mcp-headers.sh` | Prints the `Authorization` header for one credential. Claude Code runs it at each connection to an MCP server |
| `mcp-check.sh` | Prints the state of each MCP server. The `check` step runs it |
| `orca-server.sh` | Installs or runs the Orca server: `version`, `install <version>`, `run` |
| `clone-repos.sh` | Clones the repositories of the definition to the data disk. A failed clone prints its reason and does not stop the others |
| `trust-repos.sh` | Marks each main checkout as trusted for Claude Code and rejects the MCP servers of the repositories |
| `start-stacks.sh` | Starts the stack containers of the definition, on demand |

## Install

The Mac runs an installed copy in `~/.config/recinto`. It never runs the commands from a checkout
of this repository. To install or update the copy, run:

```sh
recinto/install.sh
```

The script copies `bin/` and `guest/` into `${RECINTO_HOME:-$HOME/.config/recinto}`, and `ops/`
into `ops-templates/` there. It prints one line for each file: `new`, `updated` or `same`. It does
not touch `companies/`, `environments/`, `ops/`, `developer.md` or `claude-settings.json` in that
folder. It does not delete files. A file that is in the installed copy but not in this repository
shows as `extra`. An old `ops-templates/SOUL.md.tmpl` shows that way. Nothing uses it, and you can
delete it. You can run the script again at any time.

The installed copy has this layout:

| Path | Contents | Written by |
|---|---|---|
| `bin/`, `guest/` | The commands, the guest scripts and the coder instructions | `install.sh` |
| `ops-templates/` | The template of the role file of the ops agent | `install.sh` |
| `companies/<id>.yaml` | One definition for each company | You |
| `environments/<id>/` | Optional `place-*.sh` scripts of a company, which the admin step lists | You |
| `environments/<id>/coder.md` | Optional. The company layer of the coder instructions | You |
| `environments/<id>/ops.md` | Optional. The company layer of the role file of the ops agent | You |
| `environments/<id>/claude-settings.json` | Optional. The company layer of the Claude Code user settings | You |
| `developer.md` | Optional. The personal layer of the coder instructions, for every company | You |
| `claude-settings.json` | Optional. The personal layer of the Claude Code user settings, for every company | You |
| `ops/<id>/glab/` | Only on a Mac that had the old setup: the `glab` login of the ops bot. Nothing uses it. See [The ops login](#the-ops-login) | The old `ops` step |

The commands need these tools on the Mac: `yq`, `jq`, `limactl` and `orca`.

## Add a company

The guide [Set up a Recinto environment for a new company](docs/setup-a-company.md) has every
step in order: the tokens, the definition, the build and the tests. In short:

1. Copy `examples/company.yaml` to `~/.config/recinto/companies/<id>.yaml`. The file name must
   match the `id` in the file.
2. Set the values. Each environment on the Mac needs its own `ssh_port` and `orca_server_port`.
3. Do not put secrets in the file. A credential entry is a name, a scope and a renewal note.
4. List the MCP servers of the company in the `mcp` key. See [MCP servers](#mcp-servers).

## recinto-bootstrap

```sh
~/.config/recinto/bin/recinto-bootstrap <company> [step]
```

The command reads `companies/<company>.yaml`. It holds no secrets and prints none. Each step is
safe to run again. For a first build, run the steps in this order:

| # | Step | What it does |
|---|---|---|
| 1 | `check` | Shows the state of the environment: VM, data disk, pairing, Orca versions, memory, credentials, repositories, the Node versions, the open terminals on the Orca server, the lines of the ops agent, and one line for each MCP server. It changes nothing. This is the default step |
| 2 | `vm` | Creates the data disk and the VM, and starts the VM. The VM has no mount of the Mac and no SSH agent forwarding. On a VM that exists, it applies the CPU count and the memory size of the definition |
| 3 | `provision` | Copies the values of the definition, the guest scripts, the instructions and the optional settings layers into the VM. Then it runs `provision.sh` there, which also writes the user settings of Claude Code and the MCP servers of the definition |
| 4 | `orca` | Installs the Orca server in the version of the desktop app, starts it and pairs it with the desktop |
| 5 | `admin` | Prints the steps that the admin does by hand: place the credentials, the token of each MCP server and the env files, sign in the agents. It prints the placement command of each credential, and it ends with the restart hint. It changes nothing |
| 6 | `repos` | Clones the repositories, marks them as trusted and adds them to the Orca server. It needs the git token of step 5. A failed clone does not stop the step. See [A failed clone](#a-failed-clone) |
| 7 | `ops` | Sets up the ops agent of the company, which is a Claude Code session in the ops folder of the data disk. It writes the role file, the folders, the git config and the settings of that folder, marks the folder as trusted and adds it to the Orca server. It prints the commands for the logins and the commands that a coordinator uses for the ops session. It needs a running VM and a paired Orca server |
| 8 | `start` | Starts the VM, brings the Orca server to the desktop version and waits for it. Use this step for daily work |

One more step is not part of a first build:

| Step | What it does |
|---|---|
| `restart` | Restarts the Orca server of the environment, and waits for it. Use it after a change of `~/.profile` of the VM. See [When a change reaches the sessions](#when-a-change-reaches-the-sessions) |

The steps `vm`, `orca` and `restart` stop when a change needs a restart and agent terminals are
open in the environment. Close the terminals, or set `FORCE=1` to restart anyway.

### A failed clone

When a clone fails, the `repos` step prints `FAILED <repository>` and, below it, the reason: the
lines of git that start with `remote:` or `fatal:`. It removes the `user:password@` part of a URL
from those lines. A missing credential fails at once and does not wait for input.

```
FAILED backend/api
       remote: Access denied: This operation requires a fine-grained personal access token with the following project permissions: [Code: Download]
       fatal: unable to access 'https://<forge host>/<group>/backend/api.git/': The requested URL returned error: 403
       Hint: the token of the coder does not cover this project, or it lacks this permission. Correct the token, place it again, then run the repos step again.
```

- The hint line comes when the reason names a missing permission or says 403.
- The step continues. It trusts and adds every repository that has a checkout. For a repository
  with no checkout it prints `skipped <repository> (no checkout: not trusted, not added)`.
- At the end the step names the repositories with no checkout, and its exit status is 1.
- Correct the cause and run the step again. It clones what is missing, and it trusts and adds the
  rest.

## Toolchains

The `provision` step installs the tools that `environment.toolchains` names.

| Key | Meaning |
|---|---|
| `node` | One Node version, or a list of versions. A version is a major version such as `"22"`, or a full version such as `"22.11.0"`. `nvm` installs each one. The first one is the default. Without the key, or with an empty value, the step installs no `nvm`, and the Node of apt is the only Node |
| `pnpm` | One version of pnpm. The step installs it for all users, and for each Node version |
| `yarn` | Optional. One version of yarn 1, such as `"1.22.22"`. The step installs it the same way as pnpm |
| `go` | The minor version of Go. The step installs its newest patch release. Without the key, the step installs no Go, and the lines of the versions show `go none` |
| `bun` | One version of bun |
| `apt`, `pipx`, `python_extra` | Lists of packages and of Python versions |
| `kubectl` | `true` installs `kubectl` |
| `awscli` | Optional. `true`, or a version of the AWS CLI 2 such as `"2.22.0"`. The step installs it from the installer of AWS for the architecture of the VM. With `true`, a version that is installed stays. With a version, the step installs that version |

The step prints one line with the versions. The `check` step prints one `node` line:

```
node         v22.11.0 is the default, installed with nvm: v18.20.8 v22.11.0 (definition: 22 18)
```

### Node versions

- `guest/node-versions.sh` pins the version of `nvm` in `NVM_VERSION`. It fetches the install
  script of that tag, and it checks the SHA-256 of the script in `NVM_INSTALL_SHA256`. For another
  version of `nvm`, change both values.
- A Node version that is installed stays. The value `"22"` does not move to a newer release of 22
  on a later run. For a newer release, write the full version in the definition.
- A version that you remove from the definition stays installed. Run `nvm uninstall <version>` in
  the VM to remove it.
- Each Node version has its own global packages, so the step installs pnpm and yarn in each one.
- A repository with a `.nvmrc` works with `nvm use`, when the version of the `.nvmrc` is in the
  list of the definition.
- The Node of apt stays, in `/usr/bin`. What the step installs for all users uses it: the Claude
  Code CLI and the pnpm and yarn in `/usr/local/bin`. No Node version of `nvm` holds the Claude
  Code CLI.

`nvm` is a shell function, so each kind of shell must read a file that defines it. The step writes
one line in two files of the VM user. Both lines read `guest/nvm-env.sh`.

| Shell | File that it reads | What the step writes there |
|---|---|---|
| A login shell, and `bash -lc "<command>"` | `~/.profile` | One line. It reads `nvm-env.sh` and exports `BASH_ENV` with the path of that file |
| An interactive shell that is not a login shell | `~/.bashrc` | One line at the end. It reads `nvm-env.sh` |
| A shell that is not a login shell and not interactive, such as `bash -c "<command>"` or a script | The file that `BASH_ENV` names | Nothing. The shell gets `BASH_ENV` from the process that started it |

- `nvm-env.sh` puts the default Node version on the `PATH`, unless a parent shell already chose a
  version with `nvm use`. Then the version of the parent stays.
- In a child shell, `nvm-env.sh` only defines a small `nvm` function. The first call of `nvm`
  loads the real one. So a `bash -c` costs no time for `nvm`.
- The Orca server starts with `bash -lc`, so it reads `~/.profile`. Each session that it starts
  gets the `PATH` and `BASH_ENV` from it.
- Limit: a bash that starts with an empty environment and no login shell reads none of the three
  files. It gets the Node of apt and no `nvm`. A script of `sh` gets `node` from the `PATH`, and
  no `nvm`.

## Session variables

The optional map `environment.session_env` gives variables to every session of the environment.
It is for values that are not secrets, such as a profile name, a region or the path of a
credential file.

```yaml
environment:
  session_env:
    AWS_PROFILE: agents-read-only
    AWS_REGION: eu-west-1
    AWS_CONFIG_FILE: "~/.config/recinto/credentials/aws-config"
    AWS_SHARED_CREDENTIALS_FILE: "~/.config/recinto/credentials/aws-credentials"
```

The `provision` step writes the map as one block in `~/.profile` of the VM. Recinto owns the block:

```
# >>> recinto session env: the provision step replaces this block >>>
export AWS_PROFILE="agents-read-only"
export AWS_CONFIG_FILE="$HOME/.config/recinto/credentials/aws-config"
# <<< recinto session env <<<
```

- A name has capital letters, digits and `_` only, and it starts with a letter.
- A name that contains `TOKEN`, `SECRET` or `PASSWORD`, or that ends with `_KEY`, stops the step.
  A secret is a credential file that the admin places. It is never a value of the definition.
- A value takes the same characters as the other values of the definition: letters, digits,
  spaces and `. _ / @ = : + -`.
- A value that starts with `~/` is a path in the home folder of the VM user. The block holds it
  as `$HOME/`.
- Each run replaces the block in its place. A key that you remove from the definition leaves the
  block. Without a key, the step removes the block. The other lines of `~/.profile` stay.
- A wrong name or value stops the step before it writes anything.
- A second run with the same definition changes nothing. The step prints one line:
  `session env: AWS_PROFILE, AWS_REGION (same, /home/<user>/.profile)`.

### When a change reaches the sessions

The Orca server of the environment starts with `bash -lc`, so it reads `~/.profile` once, when it
starts. Each session that it starts gets its variables from the server. So a change of
`~/.profile` reaches those sessions only after a restart of the server. This is true for:

- The session variables of this section.
- The git token. `~/.profile` exports the content of the token file. On a first build the server
  starts in the `orca` step, before the admin places the token.
- `KUBECONFIG`. `~/.profile` exports it only when the kubeconfig file is there.
- The default Node version.

To restart the server, run:

```sh
~/.config/recinto/bin/recinto-bootstrap <company> restart
```

- The step stops when agent terminals are open, because a restart closes them. Close them, or
  set `FORCE=1`.
- The `provision` step says `Restart needed` and names this command, when a run changed
  `~/.profile` or the default Node version while the server runs.
- The `admin` step ends with the same hint.
- A new content of a credential file that a variable only names, such as the file of
  `AWS_SHARED_CREDENTIALS_FILE`, needs no restart. The tool reads the file at each call.
- The `orca` step restarts the server only for a new version. `limactl shell` starts a login
  shell, so it always reads the `~/.profile` of now.

## Coder and ops agents

An agent is a colleague like any other. A limit protects it where the limit is cheap. Only two acts
are manual for the developer: the merge to a main branch and the deploy to production.

Company work always runs inside the environment of the company. That includes the ops agent. The
folder of a session decides its role: a session in the ops folder is the ops agent, and a session
in any other folder is a coder agent. Both roles run as the same Linux user.

- A coder agent works on the application repositories: code, tests, branches and merge requests.
  Its token cannot run or retry a CI job, and it cannot reach the infrastructure repositories. Its
  instructions say what is outside its reach.
- A coder agent asks the ops agent for a retry of a job and for any change in an infrastructure
  repository. It asks with the prefix `OPS:` to its coordinator, or it asks the person who started
  it.
- Inside the VM a coder agent needs no approval. The provision step adds the code root of the data
  disk to `permissions.additionalDirectories` in `~/.claude/settings.json` of the VM. A file tool
  then reads a checkout of another repository of the company without a prompt.
- The ops agent works on another layer: CI and infrastructure. It is a plain Claude Code session
  in the ops folder, `<data disk>/ops`, next to the code root. It reads the code root, and it
  never changes a file there. It clones the repositories that it changes into its own folder.
- The tools of the ops agent are the forge CLI, `kubectl`, the cloud CLI when the company has
  one, and the other ops tools that the company layer of its role file names. It reads with all
  of them, and under approval it acts with them.
- Think of the ops agent as a junior developer next to a senior one. It judges each request: read,
  routine or reserved. It does a routine thing by itself: it runs or retries a job of a pipeline
  that is not on a main branch, and it authors a change in one of its repositories on a new branch
  with a merge request. For a reserved action it writes a plan, and only the developer approves.
  The effect of a request decides its class, not the tool. See
  [Reserved actions and reserved credentials](#reserved-actions-and-reserved-credentials).
- The hard limit of each agent is its credentials. The token of the ops agent can read everything
  of the forge group, run and retry jobs, push branches and open merge requests. It cannot merge.
- The separation between the two roles is against accidents, not against intent. Both roles are
  the same Linux user, so a shell command of a coder session can open the files of the ops folder.
  The instructions tell a coder agent not to do that. A dedicated Linux user for the ops agent is
  a later hardening step.
- No role uses the auto memory of Claude Code. The role file of the ops agent has no memory
  section. The memory rules come from the personal layer of the instructions.

### The ops folder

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
  `environments/<id>/ops.md` on the Mac. A comment line before each part names its source:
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

The keys `ops.bot` and `ops.kubeconfig` are not used any more. The ops agent was an Orca bot on the
Mac before. The `ops` step never creates, changes or deletes a bot or its folder. When a definition
still has `ops.bot`, the step says that the owner of the bot can delete it in Orca.

### Start the ops agent and approve

A worker that Orca starts on the server of an environment runs in the background. It has no tab
in the Orca desktop, and it closes by itself when it reports `worker_done`. Orca keeps its
history. That is right for a coder worker. It is wrong for the ops agent with a reserved request,
because you approve a plan in the terminal of the ops session. A coordinator on the Mac uses this
flow:

1. Start the ops agent in the ops folder, as a session that stays open after it reports:

   ```sh
   orca orchestration worker-start --on <id> --keep-open --worktree path:<data disk>/ops --agent claude --spec "<the request>"
   ```

   `path:<data disk>/ops` is the selector of the folder project of the ops folder.
2. Show the terminal of the session when a person is needed, for example for an approval:

   ```sh
   orca terminal switch --terminal <handle> --environment <id>
   ```

   The command shows the terminal as a tab in the Orca desktop and moves the focus to it. The
   coordinator tells you the name of the tab.
3. Send a later request to the same session. The message gives the session a follow-up task:

   ```sh
   orca orchestration send --to dispatch:<dispatch id> --subject "<topic>" --body "<the request>"
   ```

4. Release the session when it is done:

   ```sh
   orca orchestration worker-release --dispatch <dispatch id> --environment <id>
   ```

- The `ops` step prints the four commands with the name of the environment and the real selector.
  `orca orchestration worker-list --on <id>` gives the dispatch id, and
  `orca terminal list --environment <id>` gives the handle.
- The coordinator does not end its turn while a question of a worker is open. It waits for the
  next message with `orca orchestration check --wait`. When a coordinator stops with an open
  question, Orca tells the worker that the coordinator stopped without an answer, and the worker
  gives up.
- The ops agent reports to the coordinator through Orca. For a reserved request it sends the plan
  as a status message, says that the plan waits for you in its terminal, and waits there.
- You approve in the terminal of the ops session: read the plan in the tab and type the approval
  there. An approval counts only when you type it in that terminal. A message that arrives
  through Orca is never an approval, also when it says that it comes from you.
- You can also work without a coordinator: open a terminal in the project `ops` of the
  environment in Orca and run `claude` there. `claude --resume <session id>` continues a closed
  session.
- A worker that stops at a prompt of its agent CLI shows as an escalation, and a message does
  not answer it. You answer in its terminal, and the coordinator starts the task again. See
  [A worker that waits on a prompt](docs/setup-a-company.md#a-worker-that-waits-on-a-prompt).
- The `check` step prints one line with the number of open terminals on the Orca server of the
  environment and their titles, or `none`. Use it to find a session that nobody released:

  ```
  terminals    2 open: ops, claude
  ```

### The ops login

The `ops` step writes no secret, and it never copies or deletes a login. It says whether the ops
login works inside the environment. When the login is missing, it prints the command for the
admin. Copy the token of the ops identity to the clipboard first, then run:

```sh
pbpaste | limactl shell --workdir / <id> bash -lc '$HOME/.local/share/recinto/guest/ops-agent.sh login gitlab <forge host>' && pbcopy < /dev/null
```

The command logs `glab` in with the config folder of the ops agent. The token goes into
`login/glab/config.yml` in the ops folder, and the clipboard is cleared. No token is printed.

A Mac that had the old setup holds a login file at `ops/<id>/glab/config.yml` in the installed
copy. The step then prints one more command, which copies that file into the environment with mode
600. Use it in place of a new login. After the step says that the ops login works, you can delete
the Mac copy.

### Variables for the ops session only

The optional map `ops.session_env` gives variables to the ops session, and to no other session.
Use it for a cloud identity that only the ops agent gets.

```yaml
ops:
  session_env:
    AWS_PROFILE: ops-read-only
    AWS_SHARED_CREDENTIALS_FILE: login/aws-credentials
```

- The rules for a name and a value are those of [Session variables](#session-variables). A name
  that looks like a secret stops the step.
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

### Reserved actions and reserved credentials

The ops agent classes a request by its effect, not by its tool. A call that describes, lists or
gets state is a read, with the forge CLI, `kubectl`, the cloud CLI or another ops tool. A write
in the cluster or in the cloud account is reserved. A read of a secret value is reserved too,
wherever the value lives. That an identity can do something is not an approval. A reserved
action has three cases:

1. The default identity can do it. The ops agent still writes a plan and waits. After your
   approval it runs the plan with that identity. So give the default identity a small reach: the
   instruction is the only limit here.
2. You place a reserved credential for one approved plan, as `login/reserved-<name>` in the ops
   folder. It is a short-lived file for any tool, such as a kubeconfig or the keys of a cloud CLI:

   ```sh
   limactl shell --workdir / <id> bash -lc 'umask 077; cat > <data disk>/ops/login/reserved-<name> && chmod 600 <data disk>/ops/login/reserved-<name>' < <path of the file on the Mac>
   ```

   The ops agent uses it only for the commands of the plan, for example with
   `kubectl --kubeconfig login/reserved-<name>`, or with the credentials file variable of the
   cloud CLI for one command. It cannot remove the file, because its tools cannot change a file
   in `login/`. When the plan is done, it tells you to remove the file:

   ```sh
   limactl shell --workdir / <id> rm -f <data disk>/ops/login/reserved-<name>
   ```

3. No credential in the environment can do it. The ops agent writes the exact command in the
   plan, you run it, and the ops agent checks the result with its read access.

- The `ops` step prints both commands with the real paths.
- The `check` step prints one line for each file that matches `login/reserved-*`:
  `ops reserved PRESENT (<path>). It must be there only while an approved plan runs`. It prints
  the same line for `login/kubeconfig-exec`, the name of an older version. With no such file it
  prints `ops reserved none, as it must be outside an approved plan`.

### The deny rule on the login folder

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
- The rules stop the ops session too. It does not need the file tools there: `glab`, `git` and
  `kubectl` read their files themselves. It cannot create, change or delete a file there, so you
  place and remove each reserved credential.
- What the rules do not do: they do not stop a shell command. A program that a shell command
  starts opens a file itself, and no rule sees that. Claude Code also applies the rules to a few
  file commands that it recognizes in a shell command, such as `cat`. Do not count on that.
- The rules are a guard against an accident, like the rest of the separation.

## MCP servers

The agents inside an environment get the MCP servers of the company, for example the company
memory and the task board, from the `mcp` key of the definition:

```yaml
mcp:
  - {name: company-memory, url: "https://memory.example.com/mcp", credential: memory-token}
  - {name: task-board,     url: "https://board.example.com/mcp",  credential: board-token}
```

| Key | Meaning |
|---|---|
| `name` | The name of the server in Claude Code. Letters, digits, `-` and `_`. Each name is in the list once |
| `url` | The address of the server. It must start with `https://`. It takes a host, a port and a path, and no user and no query, because those parts can hold a secret |
| `credential` | The name of the token file of the server, in `~/.config/recinto/credentials/` inside the environment. That folder also holds the git token. Letters, digits, `-`, `_` and `.` |

No token is in the definition, in this repository or in a file that every user can read:

- The `provision` step writes `/etc/claude-code/managed-mcp.json` in the VM, mode 644, owner root.
  When this file exists, Claude Code loads only its servers. The servers of a project, of a user
  and of a plugin do not load.
- Each entry of the file is `{"type":"http","url":"<url>","headersHelper":"<path of mcp-headers.sh> <credential>"}`.
  It holds a command, not a token.
- Claude Code runs `mcp-headers.sh <credential>` at each connection. The helper reads the token
  file, removes the whitespace around the token and a leading `Bearer `, and prints
  `{"Authorization":"Bearer <token>"}`. When the file is missing or empty, it prints one line to
  stderr and exits with status 1. It prints the token nowhere else.
- The admin places each token file with mode 600. The `admin` step prints one command for each
  server: copy the token to the clipboard, then run the command. It writes the clipboard into the
  token file inside the environment and clears the clipboard. The step reads and prints no token.
- For each other name in `credentials`, such as a kubeconfig, the `admin` step prints a command
  that copies one file of the Mac to `~/.config/recinto/credentials/<name>` with mode 600.
- A new token needs no `provision` run: place the file again. The next connection uses it.

On each run, the `provision` step makes the managed file equal to the list of the definition.
When the content changes, it keeps the old file as `managed-mcp.json.bak`. It sets the mode and
the owner on each run. It prints one line with the names of the servers. When the
definition has no `mcp` key, or an empty list, the step writes an empty file only when none
exists, and never changes a file that exists. To remove the last server, remove the `mcp` key and
then edit or delete the file in the VM. The step never changes a `managed-settings.json` that
exists.

The `check` step prints one line for each server of the definition:

```
mcp          company-memory: token present (memory-token), managed file yes, initialize HTTP 200
```

- `token` says whether the token file is present and not empty.
- `managed file` says whether the managed file of the VM has the server with the same URL. When it
  says no, run the `provision` step.
- `initialize` is the HTTP status code that the server gives to an MCP `initialize` request. The
  request goes from inside the VM, with the header of the helper and a timeout of 8 seconds.
  `HTTP 000` means that no answer came. `not sent` means that the token is missing. The step
  prints the status code only, never the header or the token.

## Coder instructions in layers

The `provision` step builds `~/.claude/CLAUDE.md` in the VM from up to three parts, in this order.
It replaces the file on each run.

| Part | Source on the Mac | Comment line before the part |
|---|---|---|
| Generic | `guest/coder-agent.md` in the installed copy | `<!-- recinto: generic -->` |
| Company layer, optional | `environments/<id>/coder.md` | `<!-- recinto: company -->` |
| Personal layer, optional | `developer.md` | `<!-- recinto: developer -->` |

The step prints one line that says which layers it found. You write the two optional files.
`install.sh` never touches them. A later part can add to an earlier part. Do not put a secret in a
layer: the file is plain text inside the VM.

Every session in the environment reads this file, the ops session too. The generic part starts
with the section "Your role", which names the ops folder. The step replaces the text
`{{OPS_FOLDER}}` in all three parts with the path of the ops folder of the environment.

## Claude Code settings in layers

The `provision` step merges up to two optional JSON files from the Mac into
`~/.claude/settings.json` of the VM, in this order, so the personal file wins:

| Layer | Source on the Mac |
|---|---|
| Company layer, optional | `environments/<id>/claude-settings.json` |
| Personal layer, optional | `claude-settings.json` |

- The merge is a deep merge on top of the file that is there. A key that no layer names stays as
  it is. That includes the hooks that Orca writes.
- A list in a layer replaces the list of the file. It does not add to it.
- A layer must be one JSON object, and it must not have the key `hooks`, because Orca owns the
  hooks of that file. Otherwise the step stops with a message before it writes anything.
- After the merge, the step applies the keys that Recinto owns: the code root in
  `permissions.additionalDirectories`, and the two rules of
  [the deny rule on the login folder](#the-deny-rule-on-the-login-folder) in `permissions.deny`.
  A layer cannot remove them.
- The key `tui` names the terminal renderer of Claude Code: `fullscreen` or `default`, which is
  the classic renderer. When the file and the layers have no `tui` key, the step sets
  `"tui": "fullscreen"`. Without the key, the first session on a new environment can stop at the
  notice "Try the new fullscreen renderer?". A worker that Orca starts cannot answer it, and its
  task is lost. A value in the file or in a layer always wins. For the other renderer, set
  `"tui": "default"` in your personal layer. The step prints one line, such as
  `tui: fullscreen (default of Recinto, set now)`.
- A second run with the same files changes nothing.
- A key that you remove from a layer stays in the VM. To remove it there, edit
  `~/.claude/settings.json` in the VM.
- The step prints one line that says which layers it found. `install.sh` never touches the two
  files. Do not put a secret in a layer.

## recinto-orca-sync

```sh
~/.config/recinto/bin/recinto-orca-sync
```

The Orca server in each VM must have the same version as the desktop app. Run this command by hand
after the desktop app updates. Nothing schedules it. For each company definition with a running
VM, it runs the `orca` step. When an environment has open agent terminals, the command does not
restart that server. It reports `NOT UPDATED` for that environment and exits with status 1.

## State

This is a first version. It has run on two environments. The table gives the facts of
2026-11-28. "Ran in a real VM" means the VM of the first environment. "The second environment" is
a new environment. Its build started on 2026-11-27. A row that names 2026-11-28 gives a run of
that day on the second environment, as the session of its owner reported it. "Stand-ins" means
temporary folders on the Mac, with a stand-in for `limactl` and for `orca`.

| Part | State |
|---|---|
| `check` | Tested on one environment. The lines of the MCP servers ran in a real VM. The line of the open terminals is tested with stand-ins for Orca and the VM only. On 2026-11-28 the step ran on the second environment and showed no missing item |
| `provision` | Tested on one environment |
| `start` | Tested on one environment |
| `vm`: the size change of a VM that exists | Tested on one environment |
| `orca`: the update of a paired server | Tested on one environment |
| `provision`: the settings layers and the deny rules | Ran in a real VM. The deny rules stopped the ops session: it could not create, change or delete a file in `login/`. No test of the deny rules with a coder session yet. Not tested on the second environment on 2026-11-28: both agents refused to try a read in `login/`, as their instructions say |
| `provision`: the MCP servers and their helper | Ran in a real VM |
| `provision`: the coder instructions, with their layers and the section "Your role" | Ran in a real VM |
| `provision`: the code root as a working directory | Ran in a real VM |
| `admin` and `check`: the lines of the MCP servers | Ran in a real VM |
| `ops`: the ops agent as a session in the environment | The step ran in a real VM, and its five tests passed: the session starts with no trust question; the job retry probe gives 404 for the ops agent and 403 for a coder; a production read; one approved exec with a short-lived kubeconfig; a coder question that went through a coordinator to an ops session that was kept open |
| `ops`: the variables of the ops identity | Ran in a real VM through the settings file of the ops session: the job retry probe gives 404 there, and 403 with the coder token |
| Orca sessions: the ops agent as a worker that stays open | Ran in a real VM: a coder question went through a coordinator to an ops session that was kept open. Not tested: whether a worker that is kept open shows a tab by itself |
| `provision`: several Node versions with `nvm`, with pnpm and yarn for each | Ran on the second environment, with two Node versions and yarn, and worked. Before that, the whole `provision.sh` ran in a container of Ubuntu 26.04 on arm64, with stand-ins for systemd and Docker. On 2026-11-28, `nvm use` worked in a session that the Orca server starts: the default was 22, and it was 18 after `nvm use` in a repository with a `.nvmrc` |
| `provision`: the AWS CLI | Ran on the second environment and worked. No report yet of a login to a real cluster |
| `provision`: the session variables | Ran on the second environment and worked. The line `Restart needed` ran only in the container, with a stand-in for `systemctl` |
| `provision`: the settings layers and the MCP file on a new VM | Ran on the second environment and worked |
| `provision` and `check`: a definition with no Go version prints `go none` | New. The fault showed on the second environment: an error line and an empty version. The fix is tested with stand-ins, and the whole `provision.sh` ran in a container with no optional tool: no line on stderr. On 2026-11-28 the real VM of the second environment showed `go none` |
| `provision`: `python_extra` on a new VM | New. In a container, the first run for a new user stopped with exit status 127: `pipx` had installed `uv`, but `~/.local/bin` was not on the `PATH` yet. The step now adds that folder to its `PATH`. The fix ran in the container only |
| `restart` | Ran on the second environment on 2026-11-28 and worked |
| `admin`: the placement command of each credential, and the restart hint | New. Tested with stand-ins only |
| `check`: the `node` line | New. Tested with stand-ins only |
| `ops` on a second environment, with a company layer and an empty `ops.repositories` | Ran on the second environment on 2026-11-28 and worked |
| `ops`: the role file by effect, with cloud reads and the three cases of a reserved action | An ops session ran on the second environment on 2026-11-28. A cloud read and cluster reads ran with no approval. A plan for a read of a secret value: the developer rejected it, and nothing ran. A plan for a cloud write: the developer approved it in the terminal, and it ran with the default identity. A coder question went through a coordinator. Not tested there: the case with a reserved credential |
| `ops` and `check`: reserved credentials as `login/reserved-<name>` | New. Tested with stand-ins only. Not tested on the second environment |
| `ops`: the variables of `ops.session_env` | New. Tested with stand-ins only. Not tested on the second environment |
| `vm`: the creation of a new VM and its data disk | Ran on the second environment and worked |
| `orca`: the first pairing | Ran on the second environment and worked |
| `repos` on a new VM | Ran on the second environment on 2026-11-28. The first run showed two faults: a failed clone hid its reason, and it stopped the step before the trust and the Orca projects of the repositories that did clone. The second run, after the token was corrected, worked |
| `repos`: the reason of a failed clone, and a step that continues after it | New. The fixes of the two faults are tested with stand-ins only: a local bare repository and a local HTTP server as the forge. Not tested: a real forge, and a real Orca server |
| `provision`: the default of the key `tui` | New. Tested with temporary files only. On the second environment, the first session of Claude Code 2.1.332 stopped at the notice "Try the new fullscreen renderer?". After the developer chose yes, the settings file had `"tui": "fullscreen"`, and no later session showed the notice. Not tested: a first session on a new VM where the step set the key |
| Orca sessions: a worker that stops at a prompt of its agent CLI | Seen on the second environment on 2026-11-28. After the answer in the terminal, `worker-stop` and a new `worker-start` with the same spec worked |

The commands of the plan that do not exist yet: `recinto-scaffold`, `recinto-doctor`, and a single
`recinto` command with `up` and `down`.
