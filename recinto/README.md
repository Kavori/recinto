# Recinto

Recinto builds one isolated environment for each company: a Lima VM with its own data disk.
The code, the toolchains, the agent CLIs and an Orca server run inside that VM, and the Orca desktop on the Mac pairs with it.
A company definition in YAML, with no secrets, tells the commands what to build.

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
| `provision.sh` | Installs the toolchains, the agent CLI, the agent policy, the user settings of Claude Code, the MCP servers, the credential wiring and the Orca service |
| `claude-settings.sh` | Builds `~/.claude/settings.json`: the optional settings layers, then the keys that Recinto owns. `provision.sh` runs it |
| `ops-agent.sh` | Sets up and checks the folder of the ops agent, and logs `glab` in for it. The `ops` step and the `check` step run it |
| `mcp-servers.sh` | Writes the MCP servers of the definition to `/etc/claude-code/managed-mcp.json`. `provision.sh` runs it. `mcp-servers.sh render` prints the JSON and changes nothing |
| `mcp-headers.sh` | Prints the `Authorization` header for one credential. Claude Code runs it at each connection to an MCP server |
| `mcp-check.sh` | Prints the state of each MCP server. The `check` step runs it |
| `orca-server.sh` | Installs or runs the Orca server: `version`, `install <version>`, `run` |
| `clone-repos.sh` | Clones the repositories of the definition to the data disk |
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
| 1 | `check` | Shows the state of the environment: VM, data disk, pairing, Orca versions, memory, credentials, repositories, the open terminals on the Orca server, the lines of the ops agent, and one line for each MCP server. It changes nothing. This is the default step |
| 2 | `vm` | Creates the data disk and the VM, and starts the VM. The VM has no mount of the Mac and no SSH agent forwarding. On a VM that exists, it applies the CPU count and the memory size of the definition |
| 3 | `provision` | Copies the values of the definition, the guest scripts, the instructions and the optional settings layers into the VM. Then it runs `provision.sh` there, which also writes the user settings of Claude Code and the MCP servers of the definition |
| 4 | `orca` | Installs the Orca server in the version of the desktop app, starts it and pairs it with the desktop |
| 5 | `admin` | Prints the steps that the admin does by hand: place the credentials, the token of each MCP server and the env files, sign in the agents. It changes nothing |
| 6 | `repos` | Clones the repositories, marks them as trusted and adds them to the Orca server. It needs the git token of step 5 |
| 7 | `ops` | Sets up the ops agent of the company, which is a Claude Code session in the ops folder of the data disk. It writes the role file, the folders, the git config and the settings of that folder, marks the folder as trusted and adds it to the Orca server. It prints the commands for the logins and the commands that a coordinator uses for the ops session. It needs a running VM and a paired Orca server |
| 8 | `start` | Starts the VM, brings the Orca server to the desktop version and waits for it. Use this step for daily work |

The steps `vm` and `orca` stop when a change needs a restart and agent terminals are open in the
environment. Close the terminals, or set `FORCE=1` to restart anyway.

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
- Think of the ops agent as a junior developer next to a senior one. It judges each request: read,
  routine or reserved. It does a routine thing by itself: it runs or retries a job of a pipeline
  that is not on a main branch, and it authors a change in one of its repositories on a new branch
  with a merge request. For a reserved action it writes a plan, and only the developer approves.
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
| `.claude/settings.json` | The `env` keys that switch the tools to the ops identity | The `ops` step. It merges its keys and keeps every other key |
| `login/` (mode 700) | `glab/` with the ops login, `gitconfig`, and for one approved plan `kubeconfig-exec` | The step makes the folder and the git config. The admin places the logins |
| `repos/` | The clones that the ops agent makes of the repositories that it changes | The ops agent |
| `records/` | `requests-YYYY-MM.md`, the record of every request | The ops agent |

- The role file comes from `ops-templates/ops-agent.md.tmpl` and from the optional company layer
  `environments/<id>/ops.md` on the Mac. A comment line before each part names its source:
  `<!-- recinto: generic -->` and `<!-- recinto: company -->`. The step renders the placeholders
  of the template only. The layer goes in as you wrote it.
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
| `ops.repositories` | A list of path prefixes inside the forge group that the ops agent may change, for example `["infrastructure/"]`. The `ops` step writes the list into the role file. Without it, the role file says "none yet" |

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

### Reserved credentials

- Cluster write. The ops agent has the read-only kubeconfig by default. For one approved plan,
  place a short-lived kubeconfig in the ops folder:

  ```sh
  limactl shell --workdir / <id> bash -lc 'umask 077; cat > <data disk>/ops/login/kubeconfig-exec && chmod 600 <data disk>/ops/login/kubeconfig-exec' < <path of the kubeconfig file>
  ```

  The ops agent uses it only for the commands of the plan, with `kubectl --kubeconfig`. It
  cannot remove the file, because its tools cannot change a file in `login/`. When the plan is
  done, it tells you to remove the file:

  ```sh
  limactl shell --workdir / <id> rm -f <data disk>/ops/login/kubeconfig-exec
  ```

  The `ops` step prints both commands with the real paths. The `check` step says when the file is
  present. It must be absent outside an approved plan.
- Cloud account. The ops agent has no cloud credential. It writes the exact command in the plan,
  you run it, and the ops agent checks the result with its read access.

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
  place and remove the reserved kubeconfig.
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

This is a first version. It is tested on one environment only.

| Part | State |
|---|---|
| `check` | Tested on one environment. The line of the open terminals is tested with stand-ins for Orca and the VM only |
| `provision` | Tested on one environment |
| `start` | Tested on one environment |
| `vm`: the size change of a VM that exists | Tested on one environment |
| `orca`: the update of a paired server | Tested on one environment |
| `ops`: the ops agent as a session in the environment | The step is tested with a temporary folder and stand-ins for the VM, Orca and `glab`. The ops agent first ran as a session in one environment on 2026-11-27. The old form, an Orca bot on the Mac, ran on a real setup on 2026-11-27 |
| Orca sessions: the ops agent as a worker that stays open | In the run of 2026-11-27 the ops agent was a worker that was not kept open. Its session closed and had no tab, so the developer could not approve the plan there. A coordinator fixed it by hand with a visible terminal that resumed the session. The flow of [Start the ops agent and approve](#start-the-ops-agent-and-approve) comes from that run. The flow as a whole, from the start with `--keep-open` to the release, is not yet run |
| `ops`: the variables of the ops identity | Tested by hand in one environment: with an empty `GITLAB_TOKEN` and another `GLAB_CONFIG_DIR`, `glab` does not use the coder token, and with another `GIT_CONFIG_GLOBAL`, `git` ignores the credential helper of the coder. Not yet tested through the settings file of a session |
| `provision`: the generic coder instructions | Ran on a real setup on 2026-11-27. A coder asked for a job retry and got it. The section "Your role" is new and not yet run in a VM |
| `provision`: the settings layers and the deny rules | Tested with temporary files and a stand-in for the VM. In the run of 2026-11-27 the deny rules stopped the ops session: it could not create, change or delete a file in `login/`. No test with a coder session yet |
| `vm`: the creation of a new VM | Written from the recipe. Not yet run as a command |
| `orca`: the first pairing | Written from the recipe. Not yet run as a command |
| `repos` on a new VM | Written from the recipe. Not yet run as a command |
| `provision`: the code root as a working directory | Tested with a sample settings file only. Not yet run in a VM |
| `provision`: the MCP servers and the layers of the coder instructions | Tested with temporary folders and a stand-in for the VM only. Not yet run in a VM |
| `admin` and `check`: the lines of the MCP servers | Tested with a stand-in for the VM and a local test server only. Not yet run against a real MCP server |

The commands of the plan that do not exist yet: `recinto-scaffold`, `recinto-doctor`, and a single
`recinto` command with `up` and `down`.
