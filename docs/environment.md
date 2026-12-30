# Inside an environment

This page is the reference for what the `provision` step of
[`recinto-bootstrap`](commands.md#recinto-bootstrap) builds inside the VM of a company: the
toolchains, the session variables, the MCP servers, and the layers of the instructions and of the
Claude Code settings. Each part comes from the company definition or from an optional file on the
computer. A path such as `guest/provision.sh` is relative to [`recinto/`](../recinto/README.md) in
this repository, and to `~/.config/recinto` in the installed copy.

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
  and of a plugin do not load. The agent user can change the file with `sudo`, so this is not a hard
  limit.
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
  that copies one file of the computer to `~/.config/recinto/credentials/<name>` with mode 600.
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

| Part | Source on the computer | Comment line before the part |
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

The `provision` step merges up to two optional JSON files from the computer into
`~/.claude/settings.json` of the VM, in this order, so the personal file wins:

| Layer | Source on the computer |
|---|---|
| Company layer, optional | `environments/<id>/claude-settings.json` |
| Personal layer, optional | `claude-settings.json` |

- The merge is a deep merge on top of the file that is there. A key that no layer names stays as
  it is. That includes the hooks that Orca writes.
- A list in a layer replaces the list of the file. It does not add to it.
- A layer must be one JSON object, and it must not have the key `hooks`, because Orca owns the
  hooks of that file. Otherwise the step stops with a message before it writes anything.
- After the merge, the step applies the keys that Recinto owns: the code root in
  `permissions.additionalDirectories`, and the two rules of [the deny rule on the login
  folder](agents.md#the-deny-rule-on-the-login-folder) in `permissions.deny`. A layer cannot remove
  them.
- The key `tui` names the terminal renderer of Claude Code: `fullscreen` or `default`, which is
  the classic renderer. When the file and the layers have no `tui` key, the step sets
  `"tui": "fullscreen"`. Without the key, the first session on a new environment can stop at the
  notice "Try the new fullscreen renderer?". A session that runs in the background cannot answer
  it, and its task is lost. A value in the file or in a layer always wins. For the other renderer,
  set `"tui": "default"` in your personal layer. The step prints one line, such as
  `tui: fullscreen (default of Recinto, set now)`.
- A second run with the same files changes nothing.
- A key that you remove from a layer stays in the VM. To remove it there, edit
  `~/.claude/settings.json` in the VM.
- The step prints one line that says which layers it found. `install.sh` never touches the two
  files. Do not put a secret in a layer.
