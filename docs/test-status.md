# Test status

This is a first version. It has run on two environments. The table gives the facts of
2026-11-28. "Ran in a real VM" means the VM of the first environment. "The second environment" is
a new environment. Its build started on 2026-11-27. A row that names 2026-11-28 gives a run of
that day on the second environment, as the session of its owner reported it. "Stand-ins" means
temporary folders on the computer, with a stand-in for `limactl` and for `orca`.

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
| `ops`: the role file by effect, with cloud reads and the three cases of a reserved action | An ops session ran on the second environment on 2026-11-28. A cloud read and cluster reads ran with no approval. A plan for a read of a secret value: the engineer rejected it, and nothing ran. A plan for a cloud write: the engineer approved it in the terminal, and it ran with the default identity. A coder question went through a coordinator. Not tested there: the case with a reserved credential |
| `ops` and `check`: reserved credentials as `login/reserved-<name>` | New. Tested with stand-ins only. Not tested on the second environment |
| `ops`: the variables of `ops.session_env` | New. Tested with stand-ins only. Not tested on the second environment |
| `vm`: the creation of a new VM and its data disk | Ran on the second environment and worked |
| `orca`: the first pairing | Ran on the second environment and worked |
| `repos` on a new VM | Ran on the second environment on 2026-11-28. The first run showed two faults: a failed clone hid its reason, and it stopped the step before the trust and the Orca projects of the repositories that did clone. The second run, after the token was corrected, worked |
| `repos`: the reason of a failed clone, and a step that continues after it | New. The fixes of the two faults are tested with stand-ins only: a local bare repository and a local HTTP server as the forge. Not tested: a real forge, and a real Orca server |
| `provision`: the default of the key `tui` | New. Tested with temporary files only. On the second environment, the first session of Claude Code 2.1.332 stopped at the notice "Try the new fullscreen renderer?". After the engineer chose yes, the settings file had `"tui": "fullscreen"`, and no later session showed the notice. Not tested: a first session on a new VM where the step set the key |
| Orca sessions: a worker that stops at a prompt of its agent CLI | Seen on the second environment on 2026-11-28. After the answer in the terminal, `worker-stop` and a new `worker-start` with the same spec worked |

The commands of the plan that do not exist yet: `recinto-scaffold`, `recinto-doctor`, and a single
`recinto` command with `up` and `down`. See [Coming soon](../README.md#coming-soon).
