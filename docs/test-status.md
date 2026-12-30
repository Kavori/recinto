# Test status

This is a first version. Two environments have run with it, both on GitLab.

The current tool has no automated test in this repository. The results below are from runs by hand,
up to 2026-11-28.

- **VM** means that the part ran in a real VM of one or both environments.
- **Stand-ins** means that the part ran only in a container or in temporary folders, with small
  programs in place of Lima, Orca or GitLab.

## The steps

| Part | Tested | Not tested |
|---|---|---|
| `check` | VM | The lines for open terminals and for Node versions: stand-ins only |
| `vm` | VM: a new VM with its data disk, and a change of size | |
| `provision` | VM: the toolchains, several Node versions, the AWS CLI, the session variables, the settings layers, the instructions and the MCP servers | A cluster login through the AWS CLI. The fix for `python_extra` on a new VM and the default of the key `tui`: stand-ins only |
| `orca` | VM: the first pairing, and an update of a paired server | |
| `admin` | VM: the lines of the MCP servers | The placement command of each other credential, and the restart hint: stand-ins only |
| `repos` | VM: the clones on a new VM | The reason of a failed clone, and the continuation after it: stand-ins only |
| `ops` | VM: the ops folder, the ops login, and an empty `ops.repositories` | The variables of `ops.session_env`: stand-ins only |
| `start`, `restart` | VM | |

## The limits of the roles

| Limit | Tested | Not tested |
|---|---|---|
| The coder token cannot retry a job | VM: GitLab answered 403 to the coder and 404 to the ops agent, for a job that does not exist | |
| The ops agent waits for an approval | VM: approved and rejected plans | A reserved credential as `login/reserved-<name>`: stand-ins only |
| The deny rules on the login folder | VM: they stopped the file tools of the ops agent | A coder agent |
| No agent merges | No result is recorded | The [tests of the setup guide](setup-a-company.md#8-test-it) include one part of it. The push option for an automatic merge, a comment with `/merge`, a push of a tag and the GitHub rulesets are not in them |
| The isolation of the VM | No result is recorded | See [What has not been tested](limits.md#what-has-not-been-tested) |

## The platforms

| Platform | State |
|---|---|
| GitLab, coder role and ops role | Supported |
| GitHub, coder role | The scripts have a path for it. No run is recorded, and there is no permission guide |
| GitHub, ops role | Not supported. The `ops` step stops |
| macOS on Apple silicon | Supported |
| Other computers | Not supported |

The guides [Create and check the GitLab tokens](gitlab-tokens.md) and
[Create a read-only cluster identity](cluster-read-only.md) are new. Only the commands of the second
guide that build the kubeconfig ran, with an invented cluster and token.
