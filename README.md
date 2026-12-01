# Recinto

Recinto gives each company its own isolated environment for AI coding agents on one Mac.
An environment is a Lima VM with the code on a separate data disk, its own paired Orca server, and
agents that run in auto mode inside it. The agents do the work. The developer stays the gate for
merges, production deploys and ops approvals.

"Recinto" is Spanish for an enclosure.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/recinto-architecture-dark.svg">
  <img alt="Architecture of Recinto: the Mac of the developer with the Orca desktop and an optional coordinator, the Lima VM of one company with its Orca server, the coder sessions, the ops session and the data disk, and the forge and the cluster outside. Two gates belong to the developer: merges and deploys, and the approval of ops plans." src="docs/diagrams/recinto-architecture-light.svg">
</picture>

The diagram has an interactive version with the source reference of each part:
[`docs/diagrams/recinto-architecture.html`](docs/diagrams/recinto-architecture.html). Download the
file and open it in a browser.

## Contents

- [Why](#why)
- [Architecture](#architecture)
- [Two kinds of sessions](#two-kinds-of-sessions)
- [The developer is the gate](#the-developer-is-the-gate)
- [A day with Recinto](#a-day-with-recinto)
- [Optional: a coordinator](#optional-a-coordinator)
- [Quick start](#quick-start)
- [Repository structure](#repository-structure)
- [Security model](#security-model)
- [Coming soon](#coming-soon)
- [Documentation](#documentation)
- [The legacy isolation layer](#the-legacy-isolation-layer)

## Why

A developer who works for several companies on one Mac has a problem with coding agents:

- An agent can be tricked by a poisoned README, issue, web page or MCP reply. It also makes
  mistakes.
- On a shared Mac, an agent that works for company A is one mistake away from the code and the
  tokens of company B.
- Rules for each folder on the Mac can stop that, but then each tool that an agent needs must
  get its own rule, wrapper or exception. The first generation of this repository worked that
  way. See [The legacy isolation layer](#the-legacy-isolation-layer).

Recinto moves the limit from each command to the whole environment:

- Inside the environment of a company, an agent needs no approval. It runs tests, containers and
  full stacks.
- The environment holds only the code, the tools and the credentials of that company.
- The credentials decide what an agent can do outside the environment. No agent token can merge.
- The acts that matter stay with a person: the merge, the production deploy and the approval of a
  reserved ops action.

## Architecture

Each company has one environment. `recinto-bootstrap` builds it from a company definition in YAML
that holds no secrets.

| Part | What it is |
|---|---|
| Lima VM | One VM for each company. No folder of the Mac is mounted in it, and it has no SSH agent forwarding |
| Data disk | A separate disk for each company. It holds the code root `code/`, with the repositories and their worktrees, and the ops folder `ops/`. It keeps the code when the VM stops |
| Orca server | Runs inside the VM as a service and is paired with the Orca desktop on the Mac. It starts the agent sessions. Each environment has its own server and its own port |
| Agent policy | Claude Code runs in auto mode, and the bypass mode is disabled. The code root is a working directory of every session, so no file tool asks for approval there |
| MCP servers | Only the servers of the company definition load, for example the company memory and the task board. A token is never in the definition |
| Credentials | The admin places each token as a file inside the VM. The coder role and the ops role each have their own forge token |

For the details, see [Inside an environment](docs/environment.md).

## Two kinds of sessions

The folder of a session decides its role. A session in the ops folder is the ops agent. A session
in any other folder is a coder agent.

| | Coder session | Ops session |
|---|---|---|
| Where | A repository, or a worktree of one, in the code root | The ops folder of the data disk |
| Work | Code, tests, containers, branch pushes, merge requests, reads of CI | CI jobs, the infrastructure repositories, reads of the cluster and the cloud account |
| Approval | None inside the environment | None for a read or a routine action. A reserved action needs a plan and an approval |
| Its credentials stop | A merge. A run or a retry of a CI job. Any reach to the infrastructure repositories. A write to the cluster | A merge |
| Its role file forbids | A read of the logins of the ops folder. Another way around a limit | A push to a main branch. A change of application code. A change of an identity, a token or a protected branch |

The ops agent classes each request by its effect, not by its tool:

- **Read.** It answers at once, with the evidence.
- **Routine.** It acts and reports. A routine action is a run or a retry of a job on a pipeline
  that is not on a main branch, or a change in an infrastructure repository on a new branch with
  a merge request.
- **Reserved.** It writes a plan and waits. A reserved action is any job on a pipeline of a main
  branch, any write to the cluster or the cloud account, or any read of a secret value.

### How a coder reaches the ops session

Today, a coder agent does not start the ops session, and it does not send a message to it. It
asks through the person or the session that started it:

- A coder that a person started tells that person what it needs from the ops agent and why. The
  person asks the ops session.
- A coder that runs as an orchestration worker asks its coordinator with a question that starts
  with `OPS:`. The coordinator passes the question to the ops session and returns the answer.

For the details, see [Coder and ops agents](docs/agents.md).

## The developer is the gate

Two gates belong to the developer, and no agent can pass them alone:

1. **Merge and deploy.** The developer reviews and merges in the forge, and the developer deploys
   to production. No agent token has the permission to merge. For the ops agent, a job on a
   pipeline of a main branch is always a reserved action.
2. **Ops approval.** For a reserved action, the ops agent writes a plan with five parts: what,
   target, commands, check and rollback. Then it waits in its own terminal. The developer reads
   the plan there and types the approval there. A message that arrives through Orca is never an
   approval, also when it says that it comes from the developer.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/diagrams/recinto-developer-flow-dark.svg">
  <img alt="The developer flow of Recinto. The developer starts a coder session. The session codes, tests, pushes a branch and opens a merge request. The developer reviews, merges and deploys: gate 1. When the coder needs the ops agent, the developer or a coordinator relays the request. The ops session classes it. A read or a routine action runs at once. A reserved action becomes a plan that waits for the approval of the developer in the ops terminal: gate 2." src="docs/diagrams/recinto-developer-flow-light.svg">
</picture>

Interactive version:
[`docs/diagrams/recinto-developer-flow.html`](docs/diagrams/recinto-developer-flow.html).

## A day with Recinto

The example company is `acme`.

1. Start the environment:

   ```sh
   recinto-bootstrap acme start
   ```

2. In the Orca desktop, open a terminal in a repository of the environment `acme` and run
   `claude`. The session starts with no trust question and no permission prompt.
3. Give the session its task. It writes the code, runs the tests and the containers, pushes a
   branch, opens a merge request and reads the result of CI.
4. When the session needs the ops agent, for example for a retry of a CI job, it tells you. Open
   a terminal in the project `ops` of the environment, run `claude` and ask there. A read or a
   routine action comes back with the result. For a reserved action, read the plan and type your
   approval in that terminal.
5. Review the merge request in the forge and merge it. Deploy when you decide to.
6. Before you stop, check that no terminal is open, then stop the VM. The data disk keeps the
   code.

   ```sh
   recinto-bootstrap acme check
   limactl stop acme
   ```

For the other daily tasks, such as a new token or an update of the Orca desktop, see
[Daily use](docs/setup-a-company.md#9-daily-use).

## Optional: a coordinator

You do not need a coordinator for daily work. It is an extra for a developer who drives several
sessions from the Mac.

A coordinator is an agent session on the Mac that starts and tracks workers in an environment
through Orca orchestration. With a coordinator:

- The coordinator starts a coder worker in a repository of the environment. The worker runs in the
  background and closes by itself when it reports.
- A coder worker asks the coordinator with an `OPS:` question. The coordinator starts the ops
  session with `--keep-open`, or sends the request to an ops session that is open, and returns
  the answer.
- For a reserved action, the coordinator shows the terminal of the ops session as a tab in the
  Orca desktop and tells you the name of the tab. You still type the approval in that terminal.
  The coordinator cannot approve.

For the commands, see
[Start the ops agent and approve](docs/agents.md#start-the-ops-agent-and-approve).

## Quick start

You need these tools on the Mac: Lima (`limactl`), the Orca desktop with its `orca` CLI, `yq` and
`jq`.

```sh
# Install or update the copy that the Mac runs, in ~/.config/recinto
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

The `admin` step prints the commands that place each credential. You run them by hand. The guide
[Set up a Recinto environment for a new company](docs/setup-a-company.md) has every step in order,
with the forge tokens, the expected output and the tests that prove the limits.

## Repository structure

Two generations live in this repository. Recinto is in `recinto/`. The older isolation layer for
company folders on the Mac is at the top level.

```text
.
├── README.md
├── docs/
│   ├── README.md              Index of the documentation
│   ├── setup-a-company.md     Guide: from nothing to a working environment
│   ├── commands.md            Reference: the installer, recinto-bootstrap, recinto-orca-sync
│   ├── environment.md         Reference: what the provision step builds inside the VM
│   ├── agents.md              Reference: the coder and ops roles, approvals, reserved credentials
│   ├── troubleshooting.md     What a message means and what to do
│   ├── test-status.md         What ran in a real VM and what ran with stand-ins only
│   ├── diagrams/              Archify sources (.json, .html) and exports (.svg)
│   └── legacy/                Documentation of the legacy isolation layer
├── recinto/                   Recinto
│   ├── bin/                   recinto-bootstrap and recinto-orca-sync. They run on the Mac
│   ├── guest/                 Scripts that run inside the VM, and the coder instructions
│   ├── ops/                   Template of the role file of the ops agent
│   ├── examples/company.yaml  A neutral example of a company definition
│   └── install.sh             Copies bin/, guest/ and ops/ into ~/.config/recinto
│
│   The legacy isolation layer:
├── install.sh                 Its installer
├── lib/                       Its generator, guard hooks and wrapper templates
├── scripts/                   session-fixes.py, verify.sh, kube-readonly-info.sh
├── ops/                       Its ops configuration and the cluster identities of one company
├── examples/                  Its example configuration
└── tests/                     Its tests
```

## Security model

Some limits are hard: a credential or the VM enforces them. Other limits are instructions that an
agent follows. This section says which is which.

| Limit | Kind | What it does |
|---|---|---|
| The VM of the company | Hard | A session sees only the code, the tools and the credentials of one company. No folder of the Mac is mounted, and no SSH agent is forwarded |
| The coder token | Hard | It pushes branches and opens merge requests in the application repositories. It cannot merge, it cannot run or retry a CI job, and it cannot reach the infrastructure repositories |
| The ops token | Hard | It reads the forge group, runs and retries jobs, pushes branches and opens merge requests. It cannot merge |
| The read-only cluster identity | Hard | Every session reads the cluster with it. A write needs another credential |
| The managed MCP file | Hard | Only the MCP servers of the company definition load in a session |
| The role files | Instruction | They tell each agent what to do itself, what to ask for and what to never do |
| The ops approval | Instruction | The ops agent waits for an approval that the developer types in its terminal |

Know these limits of the current version:

- The ops token can start any job. That includes the deploy job. Only the role file of the ops
  agent stops it.
- When the default identity of the ops agent can do a reserved action, the instruction is the only
  limit. Keep the default identities small.
- Both roles run as the same Linux user. A shell command of a coder session can open a file of the
  ops folder. The separation between the roles is against accidents, not against intent.
- Cloud keys that you place in an environment give every agent that gets them the whole reach of
  that cloud identity.
- Recinto does not protect against a person with bad intent at the keyboard, or against malware on
  the Mac.
- This is a first version. It has run on two environments. [Test status](docs/test-status.md) says
  what ran in a real VM and what ran with stand-ins only.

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

The index of all pages is [docs/README.md](docs/README.md).

## The legacy isolation layer

Before Recinto, this repository isolated company folders on the Mac itself, with Claude Code
settings, a sandbox, guard hooks and command wrappers for each company. Recinto replaces that
design. The layer stays in the repository because the company folder on the Mac is the fallback
when an environment is not available.

Its code is at the top level of the repository: `install.sh`, `lib/`, `scripts/`, `tests/`, `ops/`
and `examples/`. Its documentation is in [docs/legacy/](docs/legacy/README.md).
