# Recinto

Recinto runs AI coding agents in one virtual machine for each company that you work for. Each
environment has its own code, keys and tools, and the agents work freely inside it. The agents have
the instruction to leave merges, deploys and ops approvals to the engineer. Recinto does not enforce
this. You must set up GitHub or GitLab to stop a merge and a deploy. For an ops approval, the
instruction is often the only limit.

It is for an engineer who works for more than one company on one computer, and who does not want an
agent to mix their code, packages or credentials.

**State:** version 0.1.0, a first version. It is a personal project with no support promise. It has
run on two environments, both with GitLab. Read [Limits of the isolation](docs/limits.md) before you
trust it with real credentials.

**You need:**

- A Mac with Apple silicon.
- [Lima](https://lima-vm.io/docs/) 2.0 or later, which runs the virtual machines.
- [Orca](https://github.com/stablyai/orca), a desktop app that runs agent sessions, with its `orca`
  CLI. Recinto does not work without it. With Homebrew, use the full name:
  `brew install --cask stablyai/orca/orca`. The cask with the short name `orca` is another program.
- [Claude Code](https://code.claude.com/docs/en/overview) and an account for it. Recinto installs
  Claude Code in the VM, and you sign in there.
- `jq`, and the [`yq` of mikefarah](https://github.com/mikefarah/yq). Another tool with the name `yq`
  does not work.
- A GitLab account. The scripts also accept GitHub, but for the coder role only, with no permission
  guide and no recorded test.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/recinto-architecture-dark.svg">
  <img alt="Architecture of Recinto. The engineer works in the Orca desktop on the computer. The Orca desktop is paired with the Orca server in the VM of one company. The server starts the coder agents and the ops agent, which share a data disk. The agents work with GitHub or GitLab, and the ops agent reads production logs and metrics. The engineer approves ops plans, and the engineer merges and deploys." src="docs/diagrams/recinto-architecture-light.svg">
</picture>

## Why

- **Agents make mistakes.** While an agent tries to solve a problem, it can wander through the files
  of the computer. Recinto gives it a machine that has only the files of one company.
- **Do not mix concerns.** Each company has its own VM, with its own code, keys and tools.
- **Hard limits only where they matter.** Recinto sets up the VM. The tokens and the
  settings of GitHub or GitLab set the other limits, and you create those. Inside the limits, Claude
  Code runs in auto mode, so it asks for few approvals.

## How it works

Each company has one environment. `recinto-bootstrap` builds it from a YAML definition. Put
no secrets in that file.

| Part | What it is |
|---|---|
| Lima VM | One VM for each company. No folder of the computer is mounted in it |
| Data disk | A separate disk with the code and the ops folder. It keeps the code when the VM stops |
| Orca server | Runs inside the VM, paired with the Orca desktop on the computer. It starts the agent sessions |
| Agents | Claude Code in auto mode, so it asks for few approvals. Its classifier can still block an action or ask |
| Keys and tools | Each environment has its own tokens, toolchains and MCP servers. You place each token as a file inside the VM |

## Agents and roles

Recinto sets up two roles for the agents of a company. The folder where an agent runs decides its
role. A role is an instruction to the agent. The limit is what the credentials in the VM can do.

- **Coder agent.** It works in the application repositories. It writes code, runs tests and
  containers, pushes branches and opens merge requests. It leaves the merge to the engineer.
- **Ops agent.** It works on CI, infrastructure and production data, from the ops folder. It reads
  freely and does routine CI work. For a write to production, a job on a main branch or a read of
  a secret, it has the instruction to write a plan and to wait for the approval of the engineer.

The coder agent has the instruction not to do the work of ops itself. When it needs something from ops,
it tells the engineer, and the engineer brings it to the ops agent. When you use Orca orchestration, a
coordinator session can pass the question. A coordinator is an agent session that starts other sessions
through Orca.

### Tokens and scopes

An agent can do what its tokens allow. Recinto gives the structure of the two roles. It does not
fix their permissions: each company sets its own scopes. The table shows the recommended scopes.

| Token or access | Coder agent | Ops agent |
|---|---|---|
| GitLab token | The application repositories only. Push branches, open merge requests, read CI. No Merge permission, no permission to run a CI job | The whole group. The same permissions, and run or retry of a CI job. No Merge permission |
| Production tools, for example a cloud account, logs or an error tracker such as Sentry | Little access, or read-only | Read-only, so that a write needs a credential that the engineer places |
| MCP servers, for example a memory and a task board | The servers of the company | The same servers |

A company can add its own memory, MCP servers, task boards and other tools.

For the exact permissions, see [the tokens](docs/setup-a-company.md#3-github-or-gitlab) and
[the production identities](docs/setup-a-company.md#4-the-cluster-and-the-cloud-account). On GitHub,
a token that can push can also merge, so the limit must come from a ruleset. See
[What stops a merge and a CI run](docs/merge-and-ci.md).

## The engineer is the gate

1. **Merge and deploy.** The engineer merges in GitHub or GitLab and deploys to production. The
   agents have the instruction not to merge. The hard limit is yours to set: the permissions and
   the account of the token, and the rules on the main branch. See
   [What stops a merge and a CI run](docs/merge-and-ci.md).
2. **Ops approval.** The ops agent has the instruction to run a reserved action only after the
   engineer reads the plan and types the approval in the terminal of the ops agent.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/recinto-engineer-flow-dark.svg">
  <img alt="The engineer flow of Recinto. The engineer gives a task. The coder agent codes, tests and opens a merge request. The engineer reviews, merges and deploys. When the coder needs ops, the engineer asks the ops agent. The ops agent classes the request. A routine action runs at once. A reserved action becomes a plan that waits for the approval of the engineer." src="docs/diagrams/recinto-engineer-flow-light.svg">
</picture>

## A day with Recinto

The example company is `acme`.

1. Start the environment: `recinto-bootstrap acme start`.
2. In the Orca desktop, open a terminal in a repository of the environment and run `claude`.
3. Give the agent its task. It codes, tests, pushes a branch and opens a merge request.
4. If the agent needs ops, it tells you. Open a terminal in the project `ops`, run `claude` and
   ask there.
5. Review and merge in GitHub or GitLab. Deploy when you decide to.
6. Stop the VM: `limactl stop acme`. The data disk keeps the code.

## Quick start

Install the tools of the list at the top of this page. Start the Orca desktop. Then run these commands
in a checkout of this repository.

Edit the definition before you run a step. The group, the repositories and the addresses of the MCP
servers in the example are invented.

```sh
# Install or update the copy that the computer runs, in ~/.config/recinto
recinto/install.sh
export PATH="$HOME/.config/recinto/bin:$PATH"

# Write the definition of the company. Put no secrets in it
mkdir -p ~/.config/recinto/companies
cp recinto/examples/company.yaml ~/.config/recinto/companies/acme.yaml
$EDITOR ~/.config/recinto/companies/acme.yaml

# Build the environment. Each step is safe to run again
recinto-bootstrap acme check      # show the state, change nothing
recinto-bootstrap acme vm         # create the data disk and the VM
recinto-bootstrap acme provision  # toolchains, agent policy, MCP servers
recinto-bootstrap acme orca       # install the Orca server and pair it
recinto-bootstrap acme admin      # print the manual steps: tokens and sign-in
recinto-bootstrap acme restart    # after you place the git token
recinto-bootstrap acme repos      # clone the repositories and add them to Orca
recinto-bootstrap acme ops        # set up the ops folder and its role file
```

The guide [Set up a Recinto environment for a new company](docs/setup-a-company.md) has every
step in order, with the tokens and tests that check some of the limits.

You can also use VS Code or another IDE inside the environment over a remote connection, for
example Remote-SSH to the VM.

## Repository structure

```text
.
├── README.md
├── AGENTS.md                  Rules for agents that change this repository
├── CHANGELOG.md
├── LICENSE
├── SECURITY.md                How to report a vulnerability
├── docs/
│   ├── setup-a-company.md     Guide: from nothing to a working environment
│   ├── gitlab-tokens.md       Guide: create and check the GitLab tokens
│   ├── cluster-read-only.md   Guide: create a read-only cluster identity
│   ├── limits.md              What Recinto does not protect against
│   ├── merge-and-ci.md        What stops a merge and a CI run
│   ├── commands.md            Reference: the installer and recinto-bootstrap
│   ├── environment.md         Reference: what is inside the VM
│   ├── agents.md              Reference: the coder and ops roles
│   ├── troubleshooting.md     What a message means and what to do
│   ├── test-status.md         What is supported and what was tested
│   └── diagrams/              Archify sources and exports
└── recinto/
    ├── bin/                   recinto-bootstrap and recinto-orca-sync
    ├── guest/                 Scripts that run inside the VM
    ├── ops/                   Template of the role file of the ops agent
    ├── examples/company.yaml  Example of a company definition
    └── install.sh             Copies the commands into ~/.config/recinto
```

## Security model

| Limit | Who enforces it | What it does |
|---|---|---|
| The VM of the company | Recinto and Lima | No folder of the computer is mounted, and each company has its own disk and credential files. The network stays open |
| The scope of the tokens | GitHub or GitLab | A token changes only what you gave it. It reads only the private repositories that you gave it. A GitHub token also reads every public repository |
| No merge by an agent | GitHub or GitLab, when you protect the main branch | On GitLab, the token must have no Merge permission, nobody may push to the main branch, and the account of the token must not be allowed to merge. On GitHub, only the branch rules stop a merge, and an approval alone does not keep the merge for you |
| No CI run by a coder agent | GitHub or GitLab, in part | With the recommended scopes, the coder token cannot run or retry a job. The agent can open the ops token, and only an instruction stops that. A push of a branch or a tag, or a call on a merge request, can still start a pipeline |
| The role files | Nobody. They are instructions | They tell each agent what to do, what to ask for and what to never do |
| The ops approval | Nobody. It is an instruction | It tells the ops agent to wait for the approval of the engineer |

The most important open points:

- Traffic from the VM to the internet is open. A tricked agent can send code or credentials out.
- With the default settings of Lima, the VM can reach services on the loopback address of the
  computer.
- The agent user has `sudo` in the VM, and both roles are the same Linux user. The separation between
  the roles is against accidents, not against intent.
- The ops token can start any CI job that its account can start. That can include the deploy job.

For the full list, see [Limits of the isolation](docs/limits.md). For the conditions of the merge and
CI limits, see [What stops a merge and a CI run](docs/merge-and-ci.md).

## Coming soon

These items are planned. They do not exist yet.

- **A proper Recinto CLI.** One `recinto` command replaces the mix of today: the steps of
  `recinto-bootstrap`, the `place-*.sh` scripts that you write and the commands that you copy from the
  output of a step. It has commands such as `recinto doctor`, `recinto up`, `recinto down` and
  `recinto renew <credential>`.
- **Disk encryption at rest, unlocked by a YubiKey.** The data disk stays encrypted while the
  environment is not in use. `recinto up` asks for a touch of the key and a PIN, then unlocks and
  mounts the disk. Two keys are registered, and an offline recovery passphrase opens the disk when
  no key is available. Today, Recinto adds no encryption of its own to the data disk.

## Documentation

| Page | Read it when |
|---|---|
| [Set up a Recinto environment for a new company](docs/setup-a-company.md) | You build an environment, test some of its limits or look for a daily task |
| [Create and check the GitLab tokens](docs/gitlab-tokens.md) | You create the token of a role |
| [Create a read-only cluster identity](docs/cluster-read-only.md) | The company has a Kubernetes cluster |
| [Limits of the isolation](docs/limits.md) | You decide whether Recinto is safe enough for your work |
| [What stops a merge and a CI run](docs/merge-and-ci.md) | You set the rules of GitHub or GitLab |
| [Recinto commands](docs/commands.md) | You need the detail of a step of `recinto-bootstrap` |
| [Inside an environment](docs/environment.md) | You change toolchains, session variables, MCP servers, instructions or settings |
| [Coder and ops agents](docs/agents.md) | You want the roles, the approvals and the reserved credentials in detail |
| [Troubleshooting](docs/troubleshooting.md) | A step or a session shows a message that you do not expect |
| [Test status](docs/test-status.md) | You want to know what is supported and what was tested |
| [Diagrams](docs/diagrams/README.md) | You want the interactive diagrams or their sources |

## Tests, support and license

- **Tests:** the current tool has no automated test in this repository. [Test status](docs/test-status.md)
  says what ran by hand.
- **Support:** there is no support promise. You can open an issue, and it can stay without an answer.
- **Contributions:** no contributions for now.
- **Security:** to report a vulnerability in private, see [SECURITY.md](SECURITY.md).
- **License:** [MIT](LICENSE). The diagrams also contain
  [parts with their own licenses](docs/diagrams/README.md#licenses).
- **Versions:** see the [changelog](CHANGELOG.md).
