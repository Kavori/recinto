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
| `examples/company.yaml` | A neutral example of a company definition |
| `install.sh` | Copies `bin/` and `guest/` into the installed copy |

The scripts in `guest/`:

| Script | What it does |
|---|---|
| `provision.sh` | Installs the toolchains, the agent CLI, the agent policy, the credential wiring and the Orca service |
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

The script copies `bin/` and `guest/` into `${RECINTO_HOME:-$HOME/.config/recinto}` and prints one
line for each file: `new`, `updated` or `same`. It does not touch `companies/` or `environments/`
in that folder. It does not delete files. A file that is in the installed copy but not in this
repository shows as `extra`. You can run the script again at any time.

The installed copy has this layout:

| Path | Contents | Written by |
|---|---|---|
| `bin/`, `guest/` | The commands and the guest scripts | `install.sh` |
| `companies/<id>.yaml` | One definition for each company | You |
| `environments/<id>/` | Optional `place-*.sh` scripts of a company, which the admin step lists | You |

The commands need these tools on the Mac: `yq`, `jq`, `limactl` and `orca`.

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
| 7 | `start` | Starts the VM, brings the Orca server to the desktop version and waits for it. Use this step for daily work |

The steps `vm` and `orca` stop when a change needs a restart and agent terminals are open in the
environment. Close the terminals, or set `FORCE=1` to restart anyway.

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

The commands of the plan that do not exist yet: `recinto-scaffold`, `recinto-doctor`, and a single
`recinto` command with `up` and `down`.
