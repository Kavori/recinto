# The `recinto/` folder

This folder holds the source of Recinto: the commands that run on the computer, the scripts that run
inside the VM of a company, and the templates of the agent instructions. For what Recinto is and
how an engineer works with it, see the [README of the repository](../README.md).

The computer never runs the commands from a checkout. It runs an installed copy in
`~/.config/recinto`. To install or update the copy, run `recinto/install.sh` from the root of the
repository. See [Install](../docs/commands.md#install).

## Layout

| Path | Contents |
|---|---|
| `bin/recinto-bootstrap` | Builds and maintains the environment of one company. Runs on the computer |
| `bin/recinto-orca-sync` | Brings the Orca server of every running environment to the desktop version. Runs on the computer |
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

## Documentation

| Page | Contents |
|---|---|
| [Set up a Recinto environment for a new company](../docs/setup-a-company.md) | Every step in order: the tokens, the definition, the build, the tests and the daily use |
| [Recinto commands](../docs/commands.md) | The installer, each step of `recinto-bootstrap`, and `recinto-orca-sync` |
| [Inside an environment](../docs/environment.md) | Toolchains, session variables, MCP servers, and the layers of the instructions and of the settings |
| [Coder and ops agents](../docs/agents.md) | The two roles, the ops folder, the approvals and the reserved credentials |
| [Troubleshooting](../docs/troubleshooting.md) | What a message means and what to do |
| [Test status](../docs/test-status.md) | What is supported, what was tested and what was not |
| [Limits of the isolation](../docs/limits.md) | What Recinto does not protect against |
