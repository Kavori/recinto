# Recinto

Recinto runs AI coding agents securely and in isolation. Each company gets its own environment,
with its own code, keys and tools, and the agents work freely inside it. The engineer keeps the
decisions that matter: merges, deploys and ops approvals.

It is for engineers who want to drive AI agents securely and build software without worrying about
mixed packages, dependencies or company data.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/recinto-architecture-dark.svg">
  <img alt="Architecture of Recinto. The engineer works in the Orca desktop on the computer. The Orca desktop is paired with the Orca server in the VM of one company. The server starts the coder agents and the ops agent, which share a data disk. The agents work with GitHub or GitLab, and the ops agent reads production logs and metrics. The engineer approves ops plans, and the engineer merges and deploys." src="docs/diagrams/recinto-architecture-light.svg">
</picture>

## Why

- **Agents make mistakes.** While an agent tries to solve a problem, it can wander through the
  rest of the computer. Recinto keeps it inside one environment.
- **Do not mix concerns.** Each company stays separate, with its own code, keys and tools.
- **Hard limits only where they matter.** Permissions and tokens set the limits, so they do not
  block the work of an agent. Inside them, the agent works freely, and that gives better results
  than many constraints.

## How it works

Each company has one environment. `recinto-bootstrap` builds it from a YAML definition that holds
no secrets.

| Part | What it is |
|---|---|
| Lima VM | One VM for each company. No folder of the computer is mounted in it |
| Data disk | A separate disk with the code and the ops folder. It keeps the code when the VM stops |
| Orca server | Runs inside the VM, paired with the Orca desktop on the computer. It starts the agent sessions |
| Agents | Claude Code in auto mode. Inside the environment, an agent needs no approval |
| Keys and tools | Each environment has its own tokens, toolchains and MCP servers. You place each token as a file inside the VM |

## Agents and roles

Recinto sets up two roles for the agents of a company. The folder where an agent runs decides its
role.

- **Coder agent.** It works in the application repositories. It writes code, runs tests and
  containers, pushes branches and opens merge requests. It cannot merge.
- **Ops agent.** It works on CI, infrastructure and production data, from the ops folder. It reads
  freely and does routine CI work. For a write to production, a job on a main branch or a read of
  a secret, it writes a plan, and the engineer approves it.

The coder agent does not talk to the ops agent. When it needs something from ops, it tells the
engineer, and the engineer brings it to the ops agent.

### Tokens and scopes

An agent can do what its tokens allow. Recinto gives the structure of the two roles. It does not
fix their permissions: each company sets its own scopes. The table shows the recommended scopes.

| Token or access | Coder agent | Ops agent |
|---|---|---|
| GitHub or GitLab token | The application repositories only. Push branches, open merge requests, read CI. No merge, no run of a CI job | The whole group. The same permissions, and run or retry of a CI job. No merge |
| Production tools, for example a cloud account, logs or an error tracker such as Sentry | Little access, or read-only | Read-only. A write goes through a plan that the engineer approves |
| MCP servers, for example a memory and a task board | The servers of the company | The same servers |

A company can add its own memory, MCP servers, task boards and other tools.

For the exact permissions, see [the tokens](docs/setup-a-company.md#3-github-or-gitlab) and
[the production identities](docs/setup-a-company.md#4-the-cluster-and-the-cloud-account).

## The engineer is the gate

1. **Merge and deploy.** The engineer merges in GitHub or GitLab and deploys to production. No
   agent token can merge.
2. **Ops approval.** A reserved ops action runs only after the engineer reads the plan and types
   the approval in the terminal of the ops agent.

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

You need Lima (`limactl`), the Orca desktop with its `orca` CLI, `yq` and `jq`.

```sh
# Install or update the copy that the computer runs, in ~/.config/recinto
recinto/install.sh
export PATH="$HOME/.config/recinto/bin:$PATH"

# Write the definition of the company. It holds no secrets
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
step in order, with the tokens and the tests that prove the limits.

You can also use VS Code or another IDE inside the environment over a remote connection, for
example Remote-SSH to the VM.

## Repository structure

```text
.
├── README.md
├── docs/
│   ├── setup-a-company.md     Guide: from nothing to a working environment
│   ├── commands.md            Reference: the installer and recinto-bootstrap
│   ├── environment.md         Reference: what is inside the VM
│   ├── agents.md              Reference: the coder and ops roles
│   ├── troubleshooting.md     What a message means and what to do
│   ├── test-status.md         What ran in a real VM
│   └── diagrams/              Archify sources and exports
└── recinto/
    ├── bin/                   recinto-bootstrap and recinto-orca-sync
    ├── guest/                 Scripts that run inside the VM
    ├── ops/                   Template of the role file of the ops agent
    ├── examples/company.yaml  Example of a company definition
    └── install.sh             Copies the commands into ~/.config/recinto
```

## Security model

| Limit | Kind | What it does |
|---|---|---|
| The VM of the company | Hard | An agent sees only the code, the keys and the tools of one company |
| The tokens | Hard | No agent token can merge. The coder token cannot run or retry CI, and it cannot reach the infrastructure repositories |
| The role files | Instruction | They tell each agent what to do, what to ask for and what to never do |
| The ops approval | Instruction | The ops agent waits for the approval of the engineer |

Know these limits:

- The ops token can start any CI job. That includes the deploy job. Only the role file stops it.
- The ops agent works with GitLab only in this version.
- Both roles run as the same Linux user. The separation between them is against accidents, not
  against intent.
- This is a first version. It has run on two environments. See [Test status](docs/test-status.md).

For the full list, see
[Known limits of this version](docs/setup-a-company.md#11-known-limits-of-this-version).

## Coming soon

These items are planned. They do not exist yet.

- **A proper Recinto CLI.** One `recinto` command replaces the mix of today: the steps of
  `recinto-bootstrap`, the `place-*.sh` scripts, the `renew-*.sh` scripts and the commands that
  you copy from the output of a step. It has commands such as `recinto doctor`, `recinto up`,
  `recinto down` and `recinto renew <credential>`.
- **Disk encryption at rest, unlocked by a YubiKey.** The data disk stays encrypted while the
  environment is not in use. `recinto up` asks for a touch of the key and a PIN, then unlocks and
  mounts the disk. Two keys are registered, and an offline recovery passphrase opens the disk when
  no key is available. Today, Recinto adds no encryption of its own to the data disk.

## Documentation

| Page | Read it when |
|---|---|
| [Set up a Recinto environment for a new company](docs/setup-a-company.md) | You build an environment, prove its limits or look for a daily task |
| [Recinto commands](docs/commands.md) | You need the detail of a step of `recinto-bootstrap` |
| [Inside an environment](docs/environment.md) | You change toolchains, session variables, MCP servers, instructions or settings |
| [Coder and ops agents](docs/agents.md) | You want the roles, the approvals and the reserved credentials in detail |
| [Troubleshooting](docs/troubleshooting.md) | A step or a session shows a message that you do not expect |
| [Test status](docs/test-status.md) | You want to know how much of Recinto has run for real |
| [Diagrams](docs/diagrams/README.md) | You want the interactive diagrams or their sources |
