# Recinto commands

This page is the reference for the commands that run on the computer: the installer,
`recinto-bootstrap` and `recinto-orca-sync`. For a first build in order, follow the guide
[Set up a Recinto environment for a new company](setup-a-company.md). The sources are in
[`recinto/`](../recinto/README.md).

## Install

The computer runs an installed copy in `~/.config/recinto`. It never runs the commands from a
checkout of this repository. To install or update the copy, run:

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
| `ops/<id>/glab/` | Only on a computer that had the old setup: the `glab` login of the ops bot. Nothing uses it. See [The ops login](agents.md#the-ops-login) | The old `ops` step |

The commands need these tools on the computer: `yq`, `jq`, `limactl` and `orca`.

## Add a company

The guide [Set up a Recinto environment for a new company](setup-a-company.md) has every
step in order: the tokens, the definition, the build and the tests. In short:

1. Copy [`recinto/examples/company.yaml`](../recinto/examples/company.yaml) to
   `~/.config/recinto/companies/<id>.yaml`. The file name must match the `id` in the file.
2. Set the values. Each environment on the computer needs its own `ssh_port` and `orca_server_port`.
3. Do not put secrets in the file. A credential entry is a name, a scope and a renewal note.
4. List the MCP servers of the company in the `mcp` key. See
   [MCP servers](environment.md#mcp-servers).

## recinto-bootstrap

```sh
~/.config/recinto/bin/recinto-bootstrap <company> [step]
```

The command reads `companies/<company>.yaml`. It holds no secrets and prints none. Each step is
safe to run again. For a first build, run the steps in this order:

| # | Step | What it does |
|---|---|---|
| 1 | `check` | Shows the state of the environment: VM, data disk, pairing, Orca versions, memory, credentials, repositories, the Node versions, the open terminals on the Orca server, the lines of the ops agent, and one line for each MCP server. It changes nothing. This is the default step |
| 2 | `vm` | Creates the data disk and the VM, and starts the VM. The VM has no mount of the computer and no SSH agent forwarding. On a VM that exists, it applies the CPU count and the memory size of the definition |
| 3 | `provision` | Copies the values of the definition, the guest scripts, the instructions and the optional settings layers into the VM. Then it runs `provision.sh` there, which also writes the user settings of Claude Code and the MCP servers of the definition |
| 4 | `orca` | Installs the Orca server in the version of the desktop app, starts it and pairs it with the desktop |
| 5 | `admin` | Prints the steps that the admin does by hand: place the credentials, the token of each MCP server and the env files, sign in the agents. It prints the placement command of each credential, and it ends with the restart hint. It changes nothing |
| 6 | `repos` | Clones the repositories, marks them as trusted and adds them to the Orca server. It needs the git token of step 5. A failed clone does not stop the step. See [A failed clone](#a-failed-clone) |
| 7 | `ops` | Sets up the ops agent of the company, which is a Claude Code session in the ops folder of the data disk. It writes the role file, the folders, the git config and the settings of that folder, marks the folder as trusted and adds it to the Orca server. It prints the commands for the logins and for a reserved credential. It needs a running VM and a paired Orca server |
| 8 | `start` | Starts the VM, brings the Orca server to the desktop version and waits for it. Use this step for daily work |

One more step is not part of a first build:

| Step | What it does |
|---|---|
| `restart` | Restarts the Orca server of the environment, and waits for it. Use it after a change of `~/.profile` of the VM. See [When a change reaches the sessions](environment.md#when-a-change-reaches-the-sessions) |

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

## recinto-orca-sync

```sh
~/.config/recinto/bin/recinto-orca-sync
```

The Orca server in each VM must have the same version as the desktop app. Run this command by hand
after the desktop app updates. Nothing schedules it. For each company definition with a running
VM, it runs the `orca` step. When an environment has open agent terminals, the command does not
restart that server. It reports `NOT UPDATED` for that environment and exits with status 1.
