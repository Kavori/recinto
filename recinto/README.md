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
| `guest/coder-agent.md` | The instructions of a coder agent. The provision step installs them in the VM as `~/.claude/CLAUDE.md` |
| `ops/SOUL.md.tmpl` | The template of the instructions of an ops agent. The `ops` step renders it for one company |
| `examples/company.yaml` | A neutral example of a company definition |
| `install.sh` | Copies `bin/`, `guest/` and `ops/` into the installed copy |

The scripts in `guest/`:

| Script | What it does |
|---|---|
| `provision.sh` | Installs the toolchains, the agent CLI, the agent policy, the coder instructions, the credential wiring and the Orca service. It makes the code root a working directory of every Claude Code session |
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
not touch `companies/`, `environments/` or `ops/` in that folder. It does not delete files. A file that is in the installed copy but not in this
repository shows as `extra`. You can run the script again at any time.

The installed copy has this layout:

| Path | Contents | Written by |
|---|---|---|
| `bin/`, `guest/` | The commands, the guest scripts and the coder instructions | `install.sh` |
| `ops-templates/` | The template of the ops agent instructions | `install.sh` |
| `companies/<id>.yaml` | One definition for each company | You |
| `environments/<id>/` | Optional `place-*.sh` scripts of a company, which the admin step lists | You |
| `ops/<id>/glab/` | The `glab` login of the ops agent of a company. Mode 700 | The `ops` step creates the folder. The admin does the login |

The commands need these tools on the Mac: `yq`, `jq`, `limactl` and `orca`. The `ops` step needs
only `yq` and `jq`, and `glab` for the login check.

## Add a company

1. Copy `examples/company.yaml` to `~/.config/recinto/companies/<id>.yaml`. The file name must
   match the `id` in the file.
2. Set the values. Each environment on the Mac needs its own `ssh_port` and `orca_server_port`.
3. Do not put secrets in the file. A credential entry is a name, a scope and a renewal note.

## recinto-bootstrap

```sh
~/.config/recinto/bin/recinto-bootstrap <company> [step]
```

The command reads `companies/<company>.yaml`. It holds no secrets and prints none. Each step is
safe to run again. For a first build, run the steps in this order:

| # | Step | What it does |
|---|---|---|
| 1 | `check` | Shows the state of the environment: VM, data disk, pairing, Orca versions, memory, credentials, repositories. It changes nothing. This is the default step |
| 2 | `vm` | Creates the data disk and the VM, and starts the VM. The VM has no mount of the Mac and no SSH agent forwarding. On a VM that exists, it applies the CPU count and the memory size of the definition |
| 3 | `provision` | Copies the values of the definition and the guest scripts into the VM. Then it runs `provision.sh` there |
| 4 | `orca` | Installs the Orca server in the version of the desktop app, starts it and pairs it with the desktop |
| 5 | `admin` | Prints the steps that the admin does by hand: place the credentials and the env files, sign in the agents. It changes nothing |
| 6 | `repos` | Clones the repositories, marks them as trusted and adds them to the Orca server. It needs the git token of step 5 |
| 7 | `ops` | Sets up the ops agent of the company, which is an Orca bot on the Mac. It writes the `SOUL.md` of the bot from the template and points the bot folder at the ops login and the read-only kubeconfig. It needs no VM |
| 8 | `start` | Starts the VM, brings the Orca server to the desktop version and waits for it. Use this step for daily work |

The steps `vm` and `orca` stop when a change needs a restart and agent terminals are open in the
environment. Close the terminals, or set `FORCE=1` to restart anyway.

## Coder and ops agents

An agent is a colleague like any other. A limit protects it where the limit is cheap. Only two acts
are manual for the developer: the merge to a main branch and the deploy to production.

- A coder agent works inside the VM, on the application repositories: code, tests, branches and
  merge requests. Its token cannot run or retry a CI job, and it cannot reach the infrastructure
  repositories. Its instructions say what is outside its reach.
- A coder agent asks the ops agent for a retry of a job and for any change in an infrastructure
  repository. It asks with the prefix `OPS:` to its coordinator, or it asks the person who started
  it.
- Inside the VM an agent needs no approval. The provision step adds the code root of the data disk
  to `permissions.additionalDirectories` in `~/.claude/settings.json` of the VM. A file tool then
  reads a checkout of another repository of the company without a prompt. The step keeps every
  other key of that file.
- The ops agent works on another layer: CI and infrastructure. It is an Orca bot on the Mac, one
  for each company. Its instructions are the `SOUL.md` in `~/.orca/bots/<slug>/`.
- Think of the ops agent as a junior developer next to a senior one. It judges each request: read,
  routine or reserved. It does a routine thing by itself: it runs or retries a job of a pipeline
  that is not on a main branch, and it authors a change in one of its repositories on a new branch
  with a merge request. For a reserved action it writes a plan, and only the developer approves,
  in the chat of the bot.
- The hard limit of each agent is its credentials. The token of the ops agent can read everything
  of the forge group, run and retry jobs, push branches and open merge requests. It cannot merge.
  The `ops` step sets `GLAB_CONFIG_DIR` and `KUBECONFIG` in `.claude/settings.json` of the bot
  folder: a `glab` login of its own and a read-only kubeconfig. The step writes no secret. The
  admin does the login with the command that the step prints.
- The login command stores the token in the config file of `ops/<id>/glab/`, not in the keyring of
  the Mac. The keyring has one entry for each forge host, so it would replace your own `glab` login.
- A `git push` of the ops agent uses the ops login, not the credential of the developer. The `ops`
  step writes `ops/<id>/gitconfig` in the installed copy and sets `GIT_CONFIG_GLOBAL` to it. The
  file includes `~/.gitconfig`, sends `git` to the forge host over HTTPS, and takes the credential
  from `glab auth git-credential`.
- The `ops` step keeps a `SOUL.md` that Recinto did not write, unless you set `FORCE=1`.

The keys of the `ops` section of a definition:

| Key | Meaning |
|---|---|
| `ops.bot` | The name of the Orca bot that is the ops agent. Without it, the `ops` step stops |
| `ops.kubeconfig` | The read-only kubeconfig on the Mac. Without it, `KUBECONFIG` points at `ops/<id>/kubeconfig` in the installed copy |
| `ops.repositories` | A list of path prefixes inside the forge group that the ops agent may change, for example `["infrastructure/"]`. The `ops` step writes the list into the `SOUL.md`. Without it, the `SOUL.md` says "none yet" |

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
| `check` | Tested on one environment |
| `provision` | Tested on one environment |
| `start` | Tested on one environment |
| `vm`: the size change of a VM that exists | Tested on one environment |
| `orca`: the update of a paired server | Tested on one environment |
| `vm`: the creation of a new VM | Written from the recipe. Not yet run |
| `orca`: the first pairing | Written from the recipe. Not yet run |
| `repos` | Written from the recipe. Not yet run |
| `ops` | Tested with temporary folders only. Not yet run on a real bot folder |
| `provision`: the coder instructions | Written. Not yet run in a VM |
| `provision`: the code root as a working directory | Tested with a sample settings file only. Not yet run in a VM |

The commands of the plan that do not exist yet: `recinto-scaffold`, `recinto-doctor`, and a single
`recinto` command with `up` and `down`.
