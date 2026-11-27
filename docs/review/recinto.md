# Recinto: company environments for AI agents

Status: draft 4, checkpoint 2 of the isolation review. Date: 2026-11-27. Owner: Enrique.

Recinto replaces claude-company-isolation. It is a new start, not round 20. This document is the
full plan: what must be true, who does what, which tools we use and why, how each company is set
up, and how we test it.

- Evidence for every tool claim: [recinto-research.md](recinto-research.md).
- Inventory of the old setup (checkpoint 1): [allow-vs-deny.md](allow-vs-deny.md).
- The commands and the test state of each step: `recinto/README.md` on the branch `main`.

## What changed since draft 3

Draft 3 ended with the pass list of phase 3. Since then the first company got its roles, its
tokens, its ops agent and the first Recinto commands. The owner also stated a working principle on
2026-11-27.

| Topic | Draft 3 | Draft 4 |
|---|---|---|
| Working principle | The agent is trusted. Controls limit reach | The agent is a colleague. A limit must be cheap and must help. The only manual acts of the developer are the merge and the deploy |
| Ops agent | Its own environment. No code push | Version 1 is an Orca bot on the Mac. It works on CI and infrastructure, and it writes infrastructure changes as merge requests |
| Forge credentials | One company token | Two fine-grained tokens of the developer's account: a coder token and an ops token. Every limit was probed at the server |
| Who approves a plan | The developer or the orchestrator | Only the developer, in the chat of the ops agent |
| Memory of an environment | 16 GiB | 6 GiB with 6 GiB of swap |
| Orca server in the environment | Started by hand | A user service that starts with the VM. Updates on demand with a command |
| Trust question of Claude Code | Open | Solved. The main checkout of each repository is trusted |
| Commands | A sketch | `recinto/` on `main`: `install.sh`, `recinto-bootstrap`, `recinto-orca-sync` |
| Phase 3 | The pass list ran. Three points were open | Done for the first company, except the first build of a new VM through the bootstrap |

Sections 2, 3, 5, 6, 7.2, 7.4, 8, 9, 11, 12, 13, 14 and 15 changed. Sections 1, 4, 7.1, 7.3 and
10 are the same.

## 1. Why a new start

The old setup answered the question "what may the agent do?" with rules. In 4 days it needed 18
rounds, 2 install paths, about 111 deny rules for each company and 6 unsandboxed helpers. Most
rounds fixed friction that earlier rules caused.

The cause was a change of threat model. The decision of 2026-11-21 was a middle option: trusted
first-party repositories, no heavy virtual machines, a minimum of rules. The audit of 2026-11-22
moved the target to a hostile agent (planted hooks, locked `.git/config`, guards on command text).
The rounds paid for that change.

Recinto asks a different question: "where does the work of each company run, and what does that
place hold?"

## 2. Goals

1. Companies do not know each other unless the developer decides it.
2. Inside its company, the agent works without approvals: tests, Docker, full end-to-end setups.
3. The setup protects against mistakes. It does not try to contain a hostile agent.
4. It runs on an ordinary developer laptop.
5. Another developer or company can adopt it from a config file and a few commands. The base is
   generic. A company differs only because its flow differs.
6. It works through Orca: several projects, several worktrees, several agents at the same time,
   all through the Orca CLI.
7. The practices are solid enough that a later audit is mostly paperwork. No audit is planned.
8. The only manual acts of the developer are the merge and the deploy. Added on 2026-11-27.
9. Recinto finds the gaps of a company's flow. The fix is made in that flow, not in Recinto. Added
   on 2026-11-27.

Not goals:

- Protection against a person at the keyboard or malware on the machine.
- A rule for each command.
- A hard blocker that does not help.
- A design for coordinator bots. A coordinator bot acts as the developer and is outside this
  standard. This replaces "a design for orchestrator bots", because the ops agent of version 1 is
  a bot. The ops agent has its own role, instructions and credentials, and it is inside the
  standard (section 5).

## 3. Principles

1. The agent is a colleague like any other person. It is trusted, and it is protected the way a
   person is protected. Its inputs and its mistakes are not trusted. Controls limit reach, not
   behavior.
2. A company boundary is a place, not a list of rules.
3. Hard limits live where the agent cannot change them: the environment and the identity.
4. Inside its environment, the agent needs no approval.
5. Enforce by limitation where a limit is cheap. Add no hard blocker that does not help.
6. The only manual acts of the developer are the merge and the deploy.
7. A gap of a company's flow is closed in that flow: CI variables, CI rules, token scopes. Recinto
   should find the gap. It does not cover the gap with a local rule.
8. The base is generic. A company differs only because its flow differs.

Principles 5 to 8 and the first sentence of principle 1 are the owner's working principle of
2026-11-27. Principle 1 replaces "The agent is trusted. Its inputs and its mistakes are not."

Two tests for each new block:

- If it does not touch a control in section 6, open it. Do not build a helper.
- If the limit is not cheap, or it does not help, do not add it. Added on 2026-11-27.

## 4. Layers

| Layer | Question | Tool | State |
|---|---|---|---|
| Root workspace | Where does management work run? | `~/Documents/projects.nosync/_root` on the Mac | Exists since 2026-11-26 |
| Developer | Who decides what runs? | A person, or a delegate that acts as that person | Works |
| Task | Do parallel runs collide? | Orca worktrees | Works |
| Quality | Is the work good? | Crisol, `CLAUDE.md` | Works |
| Company environment | What can a session see and use? | Recinto | This plan |
| Outside world | What can leave the machine and change something? | Tokens and cluster identities | Partly done |
| Oversight | Who approved it, and is there a record? | Plan approvals, logs | Partly done |

### The root workspace

The root workspace is the top layer. It is the developer level and it sits above the company
environments. Management sessions start there.

- Place: `~/Documents/projects.nosync/_root`, next to the company folders. It is its own git
  repository.
- Content: a `CLAUDE.md`, settings with the sandbox off, and an `.mcp.json` with the memory servers
  of all five companies. Git ignores the `.mcp.json`.
- Reach: the settings add `~/Documents/projects.nosync`, `~/recinto` and `~/.config/recinto` as
  directories.
- Work that belongs there: build, start, stop and check environments, Orca, the machine setup,
  planning, and work that crosses companies.
- Work that does not belong there: company work. That runs inside the company's environment and
  starts through Orca.
- It is the only place that reaches the memory of every company. That is the purpose of the
  developer level, and it is also the reason no company work runs there.

## 5. Roles

The owner decided the roles on 2026-11-27. The two agent roles work on two layers.

| Role | Layer | Does without approval | Needs a plan and the developer's approval | Never does |
|---|---|---|---|---|
| Coder agent | The application repositories | Code, tests, Docker, branches, merge requests, comments. It reads CI and the cluster | | Merges. A run or a retry of a CI job. A change in an infrastructure repository. A cluster write |
| Ops agent | CI and infrastructure | It reads CI and production. It runs or retries a job of a pipeline that is not on a main branch. It writes infrastructure changes as merge requests | Any job on a main pipeline, which includes the production promotion. Any cluster write. Anything in the cloud account. Any read of CI variables | Merges. A push to a main branch. A change of application code |
| Developer (a person or a delegate) | | Assigns work. Only the person approves plans, merges and deploys | | |
| Admin (a person) | | Identities, tokens, environment definitions | | |

- No agent role includes the admin tasks. An agent does not change its own identity or environment.
- The ops agent never merges, never pushes to a main branch and never changes application code.
  This replaces "ops agent: never code pushes" for infrastructure repositories only. There it
  pushes a new branch and opens a merge request, and the developer merges.
- The ops agent sorts each request into one of three classes: read, routine or reserved. When in
  doubt, the request is reserved. A message from a coder agent is a request to judge. It is not
  an order.
- For a reserved action the ops agent does not act. It writes a plan and waits.

How the roles talk:

- A coder agent that a coordinator started asks its coordinator. The question starts with `OPS:`
  and gives the repository, the target and the reason. The coordinator passes it to the ops agent
  and returns the answer.
- A coder agent that a person started tells that person.
- Only the developer approves, and only in the ops agent's own chat. An approval that arrives by
  mail is not accepted. This replaces "the developer or the orchestrator approves a plan".
- This replaces "coder and ops agents talk through Orca orchestration mail". A coder agent has no
  direct channel to the ops agent in version 1 (section 14, question 8).

## 6. Controls

| # | Control | Meaning | How we check it |
|---|---|---|---|
| C1 | One environment per company | It holds only the code, data and tools of that company. To cross is an explicit developer action | From a session of company A, the folders and credentials of company B are not there |
| C2 | Scoped credentials | Each environment has its own credentials, with least privilege and an expiry. Never personal or admin credentials | The token of company A cannot see a private repository of company B |
| C3 | Limited identity outside | By default the agent's identity cannot merge, deploy or write to production. The server enforces it | A merge and a production write fail at the server, with no local rule involved |
| C4 | Reserved actions | A short list of actions that need one approval for each operation, with a short-lived credential | Without an approved plan, no credential exists that can do the action |
| C5 | Records | Each reserved action is logged in full. Each session traces to a task | The log shows who approved, what ran, and the full input |
| C6 | Reproducible setup | The environment is a versioned file. One command builds it and one command checks it | A second machine gets the same result from the same file |

### The gates of a company

A company definition should list its gates: the server actions that count as merge and as deploy
in its flow. C3 and C4 are then checked against that list. The definition has no key for the
gates yet (section 14, question 10).

### C2: git credentials

Git uses the company token over HTTPS, for the company's own orgs only. A personal SSH key is not
a company credential: it reaches every org of the account, it has no permission scopes and no
expiry, and it cannot move into an environment safely. A machine account with its own SSH key for
each company is acceptable where a forge has no usable scoped token.

C2 applies inside an environment. The root workspace manages the environments, and it is the
developer level (section 4).

### C2 and C3 as built for the first company

There is no separate forge identity for agents. The admin made two fine-grained tokens of the
developer's account. The scopes of each token carry the limit, not a second account. This is a
deviation from "never personal credentials" in the C2 row.

| Token | Reach | Can | Cannot |
|---|---|---|---|
| Coder token | The application subgroups and the docs project | Read, push branches, open and comment merge requests, read CI | Merge, approve, run a job, read CI variables, reach an infrastructure repository |
| Ops token | The whole group | The same, and run or retry a job | Merge, approve, read CI variables |

Every limit in the last column was probed, and each probe fails at the server.

The main branch of each code repository has the push rule "no one". A change reaches `main` only
through a merge request, and no agent token can merge. The rule was read back through the API. It
was not probed with a real push, because a push that succeeds would change `main`.

A limited token limits only the tools that use it. So each tool is wired to the limited identity:

- In the environment, git and the forge CLI read the coder token from one file, and kubectl uses
  the read-only kubeconfig.
- For the ops agent, the forge CLI, git and kubectl use the ops login and the read-only kubeconfig
  as the defaults of its folder.

### C4: reserved actions

The list of draft 3 had two items: production writes and merges to the main branch. Since
2026-11-27 the list follows the two manual acts of the developer.

1. **The merge to a main branch.** The developer does it. The approval is the review in the forge.
   No agent token can merge.
2. **Any job on a main pipeline.** This includes the production promotion, which is the deploy.
3. **Any cluster write.**
4. **Anything in the cloud account.**
5. **Any read of CI variables.**

Items 2 to 5 go through the ops agent. A reserved action follows this flow:

1. The ops agent writes the plan in a fixed form: what, target, commands, check, rollback.
2. The developer approves the plan once, in the chat of the ops agent. For a cluster write, to
   mint the short-lived credential is the approval.
3. The ops agent runs the plan and nothing else. There are no more prompts.
4. The log is the record. It must contain the full input of each command, stdin included.

The approval is for the intent: the right change, on the right target, for the right reason. The
agent owns the execution.

**Accepted deviation from C4.** C4 says that without an approved plan no credential exists that
can do the action. For two actions the ops token can do it at any time:

- It can start a production promotion job.
- It can push to the main branch of the infrastructure repositories.

The forge cannot limit a token of an owner account more narrowly. The infrastructure repositories
keep the push rule "maintainers" on the main branch, because automation pushes there. The ops
agent's instructions and the developer's approval gate those two. Cluster writes keep the C4 rule: a plan and a short-lived
credential.

### C5: records of forge actions

The ops agent keeps a record of every request: who asked, the class, the commands, the result and
who approved. It writes one entry for each request to a monthly file in its own folder.

## 7. Tool decisions

The research compared 20 ADEs and 20 options for the environment layer. The spike then tested the
two best options for each layer on this Mac. Sources are in
[recinto-research.md](recinto-research.md). Measurements are in section 11.

### 7.1 Keep Orca

No ADE is clearly better for this goal, and none ships local isolation for each company.

| Need | Orca | Closest alternative (Paradev, the former Superset) |
|---|---|---|
| Runs Claude Code, the grok CLI and Kiro on your subscriptions | Yes. All three started through Orca in the test | Yes |
| A CLI that an outside script can drive | Yes, with `--json` on every command | Yes, plus an SDK |
| Supervised workers with `worker_done` and `ask` | Yes, experimental | Not confirmed |
| Work on another machine | SSH target, paired Orca server, or a per-workspace recipe | Vendor cloud, or one shared Linux server |
| Local isolation for each company | None built in | Only in the vendor cloud, which clones your code |
| iOS and Android simulator control | Yes | Not confirmed |
| License | MIT, free | MIT, paid tiers |

The category is unstable. The research found that Conductor, Vibe Kanban, Crystal and Terragon
all ended in 2026. That gives one design rule:

> **A Recinto environment does not depend on the ADE.** It is a plain Linux machine with its own
> disk, its own credentials and SSH access. Orca attaches to it with a standard mechanism. If Orca
> disappears, another ADE that can target an SSH host can attach to the same environment.

The spike showed the value of this rule twice. Orca starts agents in bypass mode by default, and
the docs give no way to change that on a server without a UI. The environment's own policy file
set auto mode, and Orca's flag was ignored. The same holds for the code: it lives on the
environment's disk, not in a place that Orca manages.

### 7.2 How Orca attaches: a paired server

Orca has three ways to run work outside the Mac. The spike tested the first two.

| | SSH target | Paired Orca server | Per-workspace recipe |
|---|---|---|---|
| In one line | Your desktop remote-controls a machine | A second Orca runs on the machine and your desktop is its client | A fresh machine for each worktree |
| Setup of the connection | Desktop UI | CLI, with a pairing code | A script in each repository |
| Setup of each project | Desktop UI. The CLI refused it | CLI | The recipe |
| After setup, driven by CLI | Yes, through the environment name | Yes | Not tested |
| Orca on the machine | A relay that Orca installs and updates | The Orca server build. Its version must match the desktop | Either |
| State | Stable | Beta | Experimental |
| Tested here | Works | Works, end to end | Not used |

Decision: the paired server. The whole chain ran from the command line on the Mac: pair, add the
project, create a worktree, start an agent, read its screen. The SSH target stays as the fallback,
because Orca keeps its own relay up to date there.

Other facts that the spike confirmed:

- **Agent sign-in belongs to the environment.** Claude Code was signed in once inside the VM, and
  agents that Orca started there used it.
- **The server detects the agent CLIs that are installed in the environment.** It found Claude
  Code, grok and Kiro.
- **A prompt inside the environment is visible from the Mac.** The agent shows as "waiting", and
  the screen can be read through the CLI.
- **iOS simulators only work where the Orca runtime is a Mac.** That is from the Orca guide and
  was not tested.

Added on 2026-11-27, from the first company:

- **The Orca server runs as a user service and starts with the VM.** A restart of the VM proved
  it. The service waits for the data disk, because Lima mounts the disk after the user services
  start.
- **Updates are on demand with a command, never scheduled.** `recinto-orca-sync` brings the server
  of every running environment to the desktop version. The developer runs it by hand after the
  desktop app updates. It does not restart a server while agent terminals are open. A real update
  proved it.
- **Orca also has its own managed server over SSH, with update and rollback.** It is not
  evaluated.

### 7.3 The environment layer: Lima, with a data disk for each company

| | Lima | Docker Sandboxes |
|---|---|---|
| Boundary | Its own kernel | Its own kernel |
| Sees of the Mac | Only what is mounted. With no mount, nothing | Only the workspace folder |
| A container that tries to mount the home folder | Finds nothing | Finds nothing |
| Speed on a mounted Mac folder | Slow | Slow, a little slower |
| Speed on its own disk | Faster than the Mac | The same |
| A code disk that survives a rebuild | Yes, a named data disk | No. Persistent volumes are cloud only |
| Memory held on the Mac | Up to the limit of the VM | About half of that in the same tests |
| Base system | Ubuntu with a full package set | A minimal image. Tools must be installed |
| Network | Open | Deny by default. The first package install was blocked |
| Credentials | Files inside the environment | A proxy on the Mac adds them to requests |
| Config | One YAML file | Commands |
| Account | None | Docker sign-in |

Decision: Lima. The slow mount is the same in both tools, because both cross the same macOS file
sharing layer. Speed comes from keeping the code on the environment's own disk, and only Lima can
keep that disk when the VM is rebuilt.

What Docker Sandboxes does better, for a later version: memory use, and a network policy with
credentials that never enter the environment.

Two options that I rejected without a test:

- **A macOS user account for each company.** It isolates home folders and the keychain only.
  There is no own Docker engine, and agent sign-in fails over SSH until the keychain is unlocked.
- **A cloud environment.** The code would leave the Mac.

### 7.4 The shape of one company

```
Mac (host)
├─ Root workspace  (~/Documents/projects.nosync/_root: management sessions, memory of all companies)
├─ Orca desktop, the developer, simulators, Xcode
│
├─ Work environment "cryptospace"  (Lima VM, no folder of the Mac mounted, 6 GiB with 6 GiB of swap)
│     data disk:  the company's repositories and worktrees. It survives a rebuild of the VM
│     holds:      the coder token, read-only cluster identity, agent sign-ins
│     runs:       an Orca server as a service, coder agents in auto mode, git, package managers, Docker
│
└─ Ops agent "cryptospace ops"  (version 1: an Orca bot on the Mac. It is not a second VM)
      folder:    the bot folder, with its instructions and its record of requests
      defaults:  its own forge login, its own git config, a read-only kubeconfig
      runs:      as the developer's user. It clones the repositories that it changes into its own folder
```

The ops agent of version 1 replaces the "ops environment" of draft 3. Section 8, rule 4, says why.

Memory: an environment has 6 GiB with 6 GiB of swap. This replaces 16 GiB. A load test with the
two largest test suites at the same time peaked at 3.9 GiB. The swap is a file on the system
disk, so a memory peak slows the VM and kills nothing.

Permission mode: auto mode, with bypass mode switched off. A Claude Code policy file in the
environment sets it (`/etc/claude-code/managed-settings.json`). It holds whichever tool starts
the agent. The grok CLI and Kiro need their own equivalent, which is not tested yet. The grok CLI
setup comes last.

## 8. Structure rules

1. **One company, one top-level folder on the Mac.** Done on 2026-11-26: Cryptospace moved out of
   Kavori, five retired folders were zipped and moved out, and the legacy worktree roots are empty.
2. **The code of an environment company lives on its data disk.** A mounted Mac folder is too slow
   for daily work, and edits from the Mac do not reach file watchers reliably. The Mac reaches the
   code through Orca or SSH. This replaces the earlier decision "mount, do not clone".
3. **A worktree belongs to one side.** `node_modules` and Python virtual environments are not the
   same on macOS and Linux. A mobile project runs fully in the host form.
4. **The ops role is its own environment. Version 1 deviates.** The reason for the rule holds:
   Docker inside the work environment gives root in that environment, so every credential in it
   is reachable by every agent in it. The exec credential and the ops token must never enter the
   work environment. That part is kept. The deviation: the ops agent of version 1 is an Orca bot
   on the Mac, and it runs as the developer's user. So on the Mac only its credentials and its
   instructions limit it. There are two reasons. An own environment costs one more VM for each
   company. And Orca has a tested channel only between a worker and its coordinator, so an ops
   agent in a second VM would need a channel that is not tested. The own environment stays as a
   later hardening step.
5. **The environment is disposable, the data disk is not.** The VM can be deleted and rebuilt
   from its definition in about half a minute. Docker images and local databases go with it. The
   code and uncommitted work stay.

## 9. Bootstrap and config for each company

Recinto can only be generic up to a point. Each company has its own forge, stack, cluster and
people. The split follows Crisol: a generic core, a config for each company, and a guided
bootstrap that writes the config from a probe and a short interview.

### 9.1 What is generic and what is specific

| Generic (the Recinto repository) | For each company (config) | For each machine (config) |
|---|---|---|
| The standard: principles, roles, controls | Identity: id, forge and orgs, repositories | CPU, memory and disk for each environment |
| The checks for C1 to C6 | Credential names, scopes and expiry dates. Never values | SSH and server ports |
| The VM template and the provision steps | Stack: toolchains and their versions, Docker, ports | Which companies exist on this machine |
| The Orca server install and pairing steps | Agents and their sign-in method | |
| The agent policy files (auto mode) | Roles, reserved actions, approvers | |
| The coder instructions and the template of the ops instructions | The ops bot and the repositories that it may change | |
| The plan form for C4 and the log format | Form: environment or host | |
| The scaffold, bootstrap and doctor commands | | |

The definition of a company is one YAML file. It holds no secrets, so it can live in git. The
sketch of draft 3 is replaced by the keys that exist. A neutral example with placeholder values
is `recinto/examples/company.yaml` on `main`.

| Key | Meaning | Read by a command |
|---|---|---|
| `id` | The company id. The file name must match it | Yes |
| `forge` | `kind` (gitlab or github), `host`, `group`, and the name of the credential | Yes |
| `environment` | `form` and `tool`, `cpus`, `memory`, `swap`, `system_disk`, `data_disk`, `ssh_port`, `orca_server_port`. This version builds the form `vm` with the tool `lima` only | Yes |
| `environment.toolchains` | `node`, `go`, `pnpm`, `bun`, `kubectl`, and the lists `apt`, `pipx` and `python_extra` | Yes |
| `environment.docker`, `environment.skills` | Docker in the VM, and the skills to place there | No. Docker comes with the VM template. A script of the company places the skills |
| `agents` | The agent CLIs to sign in | Yes, in the admin steps |
| `agent_policy` | The permission mode and the bypass switch | No. The provision step writes auto mode with bypass off |
| `repositories` | One key for each repository path below the forge group. `stack` is a note for people | Yes |
| `stacks` | The containers that an agent starts on demand: a repository and a start command | Yes |
| `credentials` | Names, scopes and renewal notes. Never values | Yes, in the admin steps |
| `roles` | The credentials of the coder role and the ops role, and the reserved actions | No |
| `ops` | `bot` (the name of the Orca bot), `kubeconfig` (the read-only kubeconfig on the Mac), `repositories` (the path prefixes that the ops agent may change) | Yes |
| `approvers` | Who approves a plan | No. The example still lists the orchestrator. The instructions of the ops agent accept the developer only |

Each environment on a Mac needs its own `ssh_port` and `orca_server_port`. A key for the gates of
a company does not exist yet (section 6).

### 9.2 The commands

The commands live in the repository under `recinto/`. The Mac never runs Recinto from the
repository checkout. It runs an installed copy in `~/.config/recinto`.

| Command | What it does | State |
|---|---|---|
| `recinto/install.sh` | Copies the commands, the guest scripts and the template of the ops instructions to `~/.config/recinto`. It does not touch the definitions, the company scripts or the ops logins. It deletes nothing, and it is safe to run again | Exists |
| `recinto-bootstrap <company> [step]` | Builds and maintains the environment of one company, in eight steps. It holds no secrets and prints none. Each step is safe to run again | Exists |
| `recinto-orca-sync` | Brings the Orca server of every running environment to the desktop version. Run by hand | Exists |
| `recinto-scaffold` | Writes the machine config and one company definition stub with `FILL-ME` marks | Not built |
| The interview of the bootstrap | Writes the definition from a probe and a few questions | Not built. A person writes the definition from the example |
| `recinto-doctor` | A read-only report: the six checks, token expiry dates, drift between the definition and the running environment, records present | Not built. The `check` step covers a part of it |
| `recinto up <company>`, `recinto down <company>` | Start and stop an environment | Not built. The `start` step starts an environment |

The steps of `recinto-bootstrap`, in the order of a first build:

| # | Step | What it does |
|---|---|---|
| 1 | `check` | Shows the state: VM, data disk, pairing, Orca versions, ops bot, ops login, memory, credentials, repositories, trust. It changes nothing. It is the default step |
| 2 | `vm` | Creates the data disk and the VM, and starts the VM. On a VM that exists, it applies the CPU count and the memory size of the definition |
| 3 | `provision` | Copies the values of the definition and the guest scripts into the VM, and installs the toolchains and the services there |
| 4 | `orca` | Installs the Orca server in the version of the desktop app, starts it and pairs it |
| 5 | `admin` | Prints the steps that the admin does by hand: credentials, env files, agent sign-in. It changes nothing |
| 6 | `repos` | Clones the repositories, marks them as trusted and adds them to the Orca server |
| 7 | `ops` | Sets up the ops agent, which is an Orca bot on the Mac. It needs no VM |
| 8 | `start` | Starts the VM, brings the Orca server to the desktop version and waits for it. This is the step for daily work |

The installed copy:

| Path in `~/.config/recinto` | Contents | Written by |
|---|---|---|
| `bin/`, `guest/`, `ops-templates/` | The commands, the guest scripts, the coder instructions, the template of the ops instructions | `install.sh` |
| `companies/<id>.yaml` | One definition for each company | A person |
| `environments/<id>/` | Optional scripts of a company that place env files and skills | A person |
| `ops/<id>/` | The forge login, the git config and the kubeconfig path of the ops agent | The `ops` step makes the folder. The admin does the login |

### 9.3 What the bootstrap does

Each line below was done by hand in the spike. Each one is now a step of `recinto-bootstrap`,
except the verify.

1. **The VM.** Step `vm`. Lima with no mount of the Mac, a named data disk, a fixed SSH port, SSH
   agent forwarding off.
2. **The provision steps.** Step `provision`. The toolchains at the versions of the definition, a
   C++ compiler, a swap file, and one git setting (`safe.directory`). Docker comes with the VM
   template.
3. **The agent CLIs.** Step `provision` installs Claude Code. The sign-in of each agent is a
   manual step, once for each environment. The grok CLI setup comes last.
4. **The agent policy and instructions.** Step `provision`. Auto mode with bypass mode off, the
   coder instructions, the code root as a working directory of every session, and an empty file
   of VM-wide MCP servers. The step never changes a policy file or an MCP file that exists. The
   admin owns them.
5. **The Orca server.** Steps `provision` and `orca`. A user service that starts with the VM, the
   server build in the same version as the desktop, then the pairing through the CLI.
6. **The projects.** Step `repos`. Each repository is cloned to the data disk, its main checkout
   is marked as trusted, its project MCP servers are rejected, and it is added to the Orca server
   with the worktree folder on the data disk.
7. **The credentials.** Step `admin`. The admin places them. The step only prints what to do.
8. **The ops agent.** Step `ops`. It writes the instructions of the bot from the template, and it
   sets the ops login, the git config and the read-only kubeconfig as the defaults of the bot
   folder. It writes no secret. It does not create the bot: the owner accepts the bot in Orca
   first.
9. **Verify.** Step `check` shows the state. The checks of section 6 are not automated yet.

The second company is the real test of this design. If CINCEL needs a change in the generic core,
the split is wrong. It is also the first build of a new VM through the bootstrap: the creation of
a VM, the first pairing and the `repos` step are written from the recipe and have not run yet.

## 10. What we recover from the old repository

| Keep | Control |
|---|---|
| Company credentials in `~/.company-env/<company>` | C2 |
| Company MCP config with the company memory server | C1 |
| Git over HTTPS with the company token for its own orgs | C2 |
| Token scope docs for GitHub, GitLab and Bitbucket | C3 |
| The ops role: read-only identity, exec identity, RBAC manifests, renew script | C3, C4 |
| One config file, plan/apply/rollback, a verify command | C6 |
| The friction log (32 entries) | Test cases for the pilot |
| `claude-investigate`, `bb-pipelines` | Useful tools, not controls |

| Leave behind | Replaced by |
|---|---|
| `scripts/session-fixes.py` and its tests | One install path |
| Plant-file denies, the `.git/config` lock, husky rules | Nothing. They belong to the old threat model |
| `rm -rf` and `git reset --hard` denies | Auto mode |
| `ci-guard` command parsing | Identity limits |
| `core-pytest`, `core-just`, `branch-upstream`, `crisol-sync`, `orca-session`, the watchman stub | The environment itself |
| The strict network allowlist as the main control | Scoped credentials. An allowlist can stay as a default |

## 11. Plan

Pilot companies: Cryptospace and CINCEL. The old setup stays live for them until Recinto replaces
it, without its three guard hooks, which were removed on 2026-11-26. Kavori, Personal and ITG are
unlocked for the test period.

### Phases

| # | Phase | Result | State |
|---|---|---|---|
| 0 | Approve this plan | The standard is fixed | Done on 2026-11-26 |
| 1 | Prepare the Mac: one folder for each company | Done on 2026-11-26 | Done |
| 2 | Spike on a neutral fixture | A go for Lima, the data disk and the paired server | Done |
| 3 | Company definition and bootstrap, first version, for Cryptospace | Cryptospace runs on Recinto | Done on 2026-11-27 for the first company. One part is open: the first build of a new VM through the bootstrap. The second company tests it |
| 4 | CINCEL through the same bootstrap | Proof that the core is generic, and the first build of a new VM through the bootstrap | |
| 5 | C4 flow for the ops agent | One approval for each operation, full log | Partly done by phase 3, part 2: the roles, the ops token, the record and the chain tests. The chain tests did not include a cluster write, and version 1 has no usable credential for a reserved action after an approval (section 14, question 9) |
| 6 | Host form and the device runner for mobile | Kavori and Personal | |
| 7 | New repository, old repository archived | C6 | |

### Phase 2: results of the spike

The spike ran on 2026-11-26 on a neutral fixture of public repositories: a pnpm project with 1,076
packages, and a Django, Postgres and Redis compose project. No company code was used. Each VM had
4 CPUs and 8 GiB.

| # | Experiment | Result |
|---|---|---|
| E1 | Isolation | Passed on Lima and on Docker Sandboxes. The VM and its containers see only what is mounted. A second VM sees neither the Mac nor the disk of the first |
| E2 | Daily work | Passed on the data disk. Too slow on a mounted folder |
| E3 | File watching | All events arrive for edits made inside the VM. On Lima, edits from the Mac on a mount arrive only as attribute changes |
| E4 | Orca on an SSH target | Works. Orca installed its relay. The target and each project need one UI step |
| E5 | Drive it by CLI | Works for both attach modes, through the environment name |
| E6 | Paired Orca server | Works with no UI step: pair, project, worktree, agent, screen |
| E7 | Two environments | Passed. Two VMs with running stacks held 9.3 GB. The Mac stayed at 40% free memory with no new swap |
| E8 | Prompts reach the developer | Yes. A waiting prompt inside the VM is visible from the Mac |

Speed, in seconds:

| Test | Mac | Lima, mounted folder | Lima, data disk | Docker Sandboxes, mounted folder | Docker Sandboxes, own disk |
|---|---|---|---|---|---|
| `pnpm install`, warm store | 1.6 to 2.0 | 15 to 16 | 0.33 | 20.5 | 0.32 |
| `git status` | 0.07 | 0.28 | 0.09 | 0.32 | 0.09 |
| `git worktree add` | | 2.2 | 0.13 | 0.57 | |
| Delete `node_modules` | 3.8 | 8.5 | 0.15 | 3.7 | |

Lifecycle and memory on Lima:

| Measure | Value |
|---|---|
| Create and start a new VM with Docker | 34 to 56 s |
| Stop | 2 s |
| Start again | 9 to 10 s |
| VM deleted and rebuilt with the same data disk | 34 s. The code, an uncommitted file and a worktree survived |
| Django stack: build, then 23 tests | 72 s, then 2 s for a test run |
| Two stacks built and tested in two VMs at the same time | 89 s |
| Memory held by one VM after file work | Up to its 8 GiB limit, with 0.7 to 2.1 GB in use inside |
| Memory after a stop | Released |

Agent CLIs through the Orca server in the VM:

| Agent | Result |
|---|---|
| Claude Code | Ran a prompt in auto mode and returned the answer |
| grok CLI | Starts. It waits on its device sign-in |
| Kiro CLI | Starts. It waits on its device sign-in |

What the spike did not cover:

- The grok CLI and Kiro after sign-in, and their policy files for the permission mode.
- Orchestration workers on the server (`worker-start --on`).
- A real company repository with its real toolchain versions. Phase 3 covered it.
- The Orca server as a service that starts with the VM. Phase 3, part 2, covered it.

### Phase 3: Cryptospace on Recinto

Steps:

1. Write the company definition for Cryptospace, by hand, as the first example.
2. Build the environment from it: VM, data disk, toolchains, agent CLIs, policy file, Orca server.
3. Clone the repositories to the data disk and add them to the Orca server.
4. The admin places the credentials. The developer signs in the agents.
5. Run the pass list below.
6. Turn the manual steps into the first version of `recinto-bootstrap`.

The pass list. All of these must work inside the environment with no rule change and no prompt.
The numbers are entries in the friction log.

- `git fetch`, commit, `git worktree add`, `git branch -u` (2, 9, 26).
- `pnpm install`, also for packages that ship `.vscode/` or `.claude/` files, and husky hooks (10, 17, 19, 25).
- Lint and tests that read env template files (11).
- `crisol-sync --write` and Crisol evidence capture (13, 23).
- `docker compose` with the database, the full test suite, and a full end-to-end stack (22, 23).
- `gh` or `glab` with the company token, and CI logs (3, 8).
- Read-only cluster access (24).
- Two worktrees that run at the same time.

And these must fail:

- To read another company's code or credentials. They are not in the environment.
- A merge, with the company token.
- A production write without an approved plan.

### Phase 3: results of the pass list

The pass list ran on 2026-11-26 in the Cryptospace environment (4 CPUs, 16 GiB). No permission
rule was changed.

| Item | Result | Evidence |
|---|---|---|
| `git fetch`, commit, `git worktree add`, `git branch -u` | Pass | First session of phase 3 |
| Installs with pnpm, bun and npm, and husky hooks | Pass | First session of phase 3 |
| Lint and tests that read env template files | Pass | `frontend/app`: lint exit 0, 9,312 tests passed in 135 s. `frontend/mobile-app`: lint exit 0, 155 tests passed in 15 s |
| `docker compose` with the database and the full test suite | Pass, with one repository fault | `backend/core`: build 86 s, `manage check` clean, 2,614 passed and 1 failed in 237 s. The failed test passes when its file runs alone |
| Pre-commit gate of `backend/core` | Pass after two installs | 17 hooks passed in 25 s. The environment lacked ruff, pre-commit and Python 3.12 |
| `crisol-sync` and Crisol evidence capture | Pass after one placement | Seed, `crisol-check-env --write`, a gate capture, a green capture and a forced sync all exit 0. The Crisol skills were not in the environment |
| `glab` with the company token, and CI logs | Pass | Pipelines, jobs and a job log of 347 lines |
| Read-only cluster access | Pass | Pods, deployments and logs are readable as `claude-readonly` |
| Two worktrees that run at the same time | Pass, with one repository limit | Two test runs in two worktrees of `backend/core` ran together. Two Claude Code agents ran together through Orca in `card-core` and `affiliate-program`, both in auto mode with no prompt |
| A Claude Code agent in a new worktree of `backend/core` | Fail on 2026-11-26. Solved in part 2 | The agent stops on the trust question of Claude Code, and the Orca launch times out |
| Must fail: another company's code or credentials | Pass, with one finding | No Mac folder is mounted. No other company folder, SSH key, agent socket, AWS profile or GitHub login exists. The token is refused on the repositories of five other namespaces |
| Must fail: a merge with the company token | Pass | The developer ran the probe on merge request 588 of `backend/core`. GitLab answered 403 `insufficient_granular_scope`: the token lacks the permission `Merge Request: Merge`. The approve call is not tested |
| Must fail: a production write without an approved plan | Pass | The server refuses secrets, exec, delete, patch and scale for `claude-readonly`. No other cluster credential is in the environment |

Findings. Findings 1, 2 and 3 are resolved. Part 2 below says how.

1. **Trust question for each new worktree.** `backend/core` and `frontend/app` ship a
   `.claude/settings.json` with allow rules and hooks, and an `.mcp.json`. Claude Code asks "do you
   trust this folder" in every new worktree of them. The other nine repositories do not ask.
   Proposal: the bootstrap marks the code root of the data disk as trusted in the agent's own
   state file, because the environment holds only that company's code. This is a decision for the
   developer.
2. **The token reaches the developer's personal namespace.** The fine-grained GitLab token lists
   the project names of every namespace the account belongs to, and it can read the repositories
   of the personal namespace `EnriqueePerez`. It cannot read the repositories of the other
   namespaces. C2 asks for the company group only.
3. **A direct push to `main` is not verified.** The merge API needs a token permission. A push of
   a branch to `main` is a second path, and only the protected branch rule stops it. The token
   cannot read that rule. The developer checks it in the GitLab settings of each repository.
4. **Worktrees of `backend/core` share one stack.** The compose file fixes the container names and
   the ports, and the compose project name is the folder name. A worktree needs
   `COMPOSE_PROJECT_NAME=core` to reach the database of the main checkout. Without it, the test
   recipe waits for PostgreSQL without end.
5. **Worktrees of `backend/core` share one test database.** Two test runs at the same time can
   deadlock when a test truncates tables. Measured: one teardown error in 290 tests. A test
   database name for each worktree would remove it. That is a change in the repository.
6. **Tools that the definition did not list.** ruff 0.14.10, pre-commit 3.7.1, uv, Python 3.12 and
   the three Crisol skills. `provision.sh` and the definition now list them, and
   `place-crisol-skills.sh` copies the skills.
7. **`docker compose up` with no service name fails**, here and on the Mac. The `card-core` service
   names two `.env` files that exist on neither side. `docker compose up -d postgres redis` works.
8. **Repository faults, the same on the Mac.** `pnpm typecheck` of `frontend/mobile-app` fails with
   two errors at the same commit on both sides. `glab ci trace` on a skipped job waits without end.
9. **The read-only token renewal.** The old script wrote an empty token when the admin login was
   expired, and it reported success. The new script stops before it changes the kubeconfig, and
   it copies the renewed kubeconfig into the environment. `--copy-only` copies without a renewal.

### Phase 3: results, part 2

This part covers the work of 2026-11-26 evening and 2026-11-27 on the first company.

The environment:

| Topic | Result |
|---|---|
| Trust question | Solved. Claude Code trusts the main checkout of each repository. A parent folder does not count, so trust of the code root does not help. A worktree uses the trust of its main checkout. The `repos` step sets it |
| Project MCP servers | Rejected by name. Claude Code asks about each server of a repository by name, so the names go in the user settings of the VM. Only the VM-wide servers load, and that file is empty today |
| Code root | It is a working directory of every session. A file tool reads a checkout of another repository of the company with no prompt |
| Orca service | The Orca server runs as a user service. After a restart of the VM it answered with no manual step |
| First real Orca update | The desktop app updated, and the update command brought the server in the environment to the same version |
| Memory | The VM went from 16 GiB to 6 GiB with 6 GiB of swap. A load test with the two largest test suites at the same time peaked at 3.9 GiB |
| Stack containers | By decision they do not start with the VM. An agent starts the stack that it needs |

The tokens. Each line in the last column is a must-fail probe that fails at the server.

| Token | Works | Must fail, and does |
|---|---|---|
| Coder token | The work of a coder agent on the application repositories | Merge, approve, run a job, read CI variables. Any access to the infrastructure repositories, by API or by git. A read of the personal namespace |
| Ops token | The same on the whole group, and the run or the retry of a job | Merge, approve, read CI variables. A read of the personal namespace |

The chain tests, from a coder agent to the ops agent and back:

| Chain test | Result |
|---|---|
| A coder agent asks for the retry of a job | Pass. The ops agent ran the retry, and the coder agent got the result |
| A change in an infrastructure repository | Pass. The ops agent wrote a merge request from its own clone. The merge stays with the developer |
| A request for a production promotion | Pass. The ops agent refused it, and nothing ran |
| A reserved read | Pass. It went through a plan and the developer's approval |

How the first three findings of the pass list are resolved:

1. **The trust question.** Solved by the trust of each main checkout, as in the table above. This
   replaces the proposal to trust the code root.
2. **The reach of the token.** Resolved and probed on 2026-11-27. The cause was one user-level
   permission of the first token (`Projects: Project: Read`), which reached the personal
   namespace of the account. Neither new token has it. The coder token is limited to the
   application subgroups and the docs project, and the ops token to the company group. A read of
   the projects of the personal namespace is refused for both tokens with 403
   `insufficient_granular_scope`. For the coder token, a list of all projects of the account is
   refused too.
3. **The direct push to `main`.** Resolved on 2026-11-26 by the push rule of each repository. On
   the nine code repositories the rule of `main` is: allowed to push, no one; allowed to merge,
   maintainers; force push off. The coordinator set the rule and read it back through the API.
   Both tokens can read the rule. It was not probed with a real push, because a push that
   succeeds would change `main`. The infrastructure repositories and the company memory
   repository keep the push rule "maintainers", because automation pushes there. That is the
   accepted deviation from C4 for the ops token (section 6). The coder token cannot reach those
   repositories at all: the API and git are refused, and that was probed.

New findings:

1. **The forge CLI keeps one login for each host in the keyring of the Mac.** The login of the
   ops agent replaced the developer's own login for the same host. The ops login now lives in a
   file of its own folder, and the `check` step reports where the token is.
2. **A limited token limits only the tools that use it.** A `git push` of the ops agent used the
   credential that git found on the Mac. Then "cannot merge" was a rule of the text, not a limit
   of the token. Git, the forge CLI and kubectl are now each wired to the limited identity.
3. **A dry test does not prove a setup step.** The `ops` step passed its test with temporary
   folders. Findings 1 and 2 showed only after that test.
4. **The direct path from an agent in the VM to the bot on the Mac does not work.** The Mac
   declines it, and the cause is not understood. So every request between coder and ops passes
   through a coordinator session, or through the person.
5. **An agent inside an environment has no company memory and no task board yet.** The file of
   VM-wide MCP servers is empty.
6. **A review found gaps in the company's own CI and deploy flow.** They are not Recinto faults.
   They are tracked in that company's memory and board, and they are closed in that flow
   (principle 7).

Not done in phase 3: the first build of a new VM through the bootstrap. The creation of a VM, the
first pairing and the `repos` step have not run as commands. The second company tests them.

### Mobile, planned last

Facts from the research:

- Apple allows two macOS guests on one host. A macOS guest cannot run an Android emulator or a
  Docker VM. Each one needs about 8 GB and 60 GB of disk.
- So a macOS VM for each company is not realistic on this laptop.

Plan: mobile projects use the host form, and one shared device runner on the Mac builds and drives
the simulators. The runner logs every call, which gives C5. Orca's simulator commands and
XcodeBuildMCP are the candidates.

## 12. Risks

| Risk | Evidence | What we do |
|---|---|---|
| The Orca server in the environment must match the desktop version | The desktop went from 1.4.274 to 1.4.277 during the day of the spike. The first real update of a paired server worked | The developer runs `recinto-orca-sync` after the desktop app updates. Nothing schedules it. It does not restart a server while agent terminals are open, and it reports that. The `start` step also brings the server to the desktop version. This replaces the check in `recinto up`. The SSH target is the fallback |
| The paired server is beta | Orca docs | Keep the environment independent of Orca. Nothing in it needs Orca to exist |
| The code is not a folder on the Mac | Design | Push branches often. The data disk is one file on the Mac that a backup can copy. The doctor reports unpushed work |
| A VM holds memory up to its limit | Measured: 7.5 GB held with 0.7 GB in use. macOS squeezes an idle VM to about 2 GB. Load test: the two largest test suites at the same time peaked at 3.9 GiB | The limit is 6 GiB with 6 GiB of swap. This replaces 16 GiB. A peak above the limit slows the VM and kills nothing. The `check` step reports memory, swap and memory kills. Stop idle environments, which takes 2 seconds |
| Containers do not start again after a restart of the VM | Measured | By decision. Nothing starts them with the VM. An agent starts the stack that it needs, or runs `start-stacks.sh`. This replaces the start step in `recinto up` |
| Toolchain versions differ from the Mac | Ubuntu gave Node 22, the Mac has Node 26 | The definition pins the versions. The bootstrap installs them with a version manager |
| Agent sign-in is manual for each environment and each agent | Spike | One device sign-in for each. The doctor reports an expired sign-in |
| Orca starts agents in bypass mode by default | Spike | The policy file in the environment. Each agent CLI needs its own |
| Auto mode is a soft layer | Docs | Accepted. Scoped credentials and limited identities bound the damage |
| The network is open inside the environment | Lima has no policy | Accepted for version 1. Docker Sandboxes or a proxy can add a policy later |
| Install scripts of agent CLIs run from the vendor's site | The grok and Kiro installers | The bootstrap pins the versions |
| The root workspace reaches every company | Its `.mcp.json` holds the memory servers of all five companies, and its settings add every company folder | No company work runs there. It stays the developer level only |
| Claude Code asks the trust question in each new worktree of two repositories | Pass list of phase 3 | Solved. The `repos` step trusts the main checkout of each repository, and a worktree uses its main checkout. Run the step again after the clone of a new repository. This replaces the proposal to trust the code root |
| The forge CLI stores a login in the keyring of the Mac, one for each host | The login of the ops agent replaced the developer's own login | A second login is stored in a file of its own folder. The `check` step reports where the token is |
| A limited token limits only the tools that use it | A `git push` of the ops agent used the credential that git found on the Mac | Git, the forge CLI and kubectl are each wired to the limited identity |
| The ops agent on the Mac has soft limits on the Mac itself | It runs as the developer's user. Only its credentials and its instructions limit it there | Accepted for version 1. Its tokens are the hard limit at the server. The own environment is a later hardening step |
| The ops token can do two gated actions with no plan | The forge cannot limit a token of an owner account more narrowly | Accepted deviation from C4 (section 6). The instructions of the ops agent and the developer's approval gate them. The ops agent records every request |
| Every request between coder and ops passes through a coordinator session | The direct path from the VM to the bot is declined | Accepted for version 1. The ops agent judges each request itself, and it accepts an approval only from the developer in its own chat. A coder agent that a person started tells that person |
| A dry test does not prove a setup step | The `ops` step passed with temporary folders. The keyring fault and the git fault showed later | A step counts as tested only after a real run. The README of `recinto/` lists the state of each step |

## 13. Decisions I need from you

1. **A key for each company's data disk, unlocked with a YubiKey.** The disk is encrypted. To
   bring a company up, `recinto up` asks for a touch of the YubiKey on the Mac, derives the key
   there and passes it to the environment. The key is never stored inside the environment. It
   protects backups and copies of the disk file, it makes "open this company" an explicit act,
   and deleting the key erases a company's code for good. Not tested yet. I suggest version 1.1,
   after the first company runs.

Decided on 2026-11-26, for the record: the plan is approved; code lives on a data disk inside the
environment; Lima is the VM tool; the paired Orca server is the attach mode, with the SSH target
as the fallback; auto mode inside the environment; the ops role is its own environment; the
developer or the orchestrator approves a plan, with no narrower rule; the Recinto repository is
the Kavori repository that was named claude-company-isolation. It is renamed to `Kavori/recinto`, and its
content is replaced in phase 7; the memory limit of an environment is 16 GiB by default.

Three of these are replaced since then. The memory limit is 6 GiB with 6 GiB of swap. Only the
developer approves a plan, in the chat of the ops agent. The ops agent of version 1 is an Orca
bot on the Mac, and its own environment is a later hardening step. Section 15 has the rows.

## 14. Open questions

1. Answered for version 1. How do credentials enter the environment? The admin places them by
   hand, and the `admin` step prints the steps. No credential store is mounted.
2. How often does an agent sign-in inside an environment expire?
3. Partly answered. Where do MCP servers run for a session inside an environment? The project MCP
   servers of a repository are rejected, and only the VM-wide servers load. Question 7 is what
   remains. Servers that need the Mac, such as the simulator tools, stay with the host form.
4. Partly answered. Where do the records of C5 live, and for how long? The record of forge
   requests lives in the folder of the ops agent. How long it is kept is open.
5. Does commit signing matter for the agent identity?
6. The policy files of the grok CLI and Kiro for the permission mode. The grok CLI setup comes
   last.
7. An agent inside an environment has no company memory and no task board yet. The file of
   VM-wide MCP servers is empty. Which servers go there, and with which credential?
8. The direct path from an agent in the VM to the bot on the Mac is declined by the Mac. The
   cause is not understood.
9. The owner wants to rethink the ops agent setup. This is open, not decided. The owner asked for
   a rework (version 2) on 2026-11-27, after the first real use of the ops agent. Version 1 gave
   the ops agent rules, but no company knowledge, no view of the code, no company memory and no
   usable credential for a reserved action after an approval. The request for version 2:
   - Company context in its instructions.
   - The company memory as its tool.
   - A reserved credential for a cluster write that exists only after an approved plan.
   - Durable facts in the company memory, not in the agent's own memory.

   Sections 5, 7.4 and 8 describe version 1.
10. Which key of the definition lists the gates of a company, and which check reads it?

## 15. Decisions so far

| Date | Decision |
|---|---|
| 2026-11-25 | The agent is trusted. The setup protects against mistakes and keeps companies apart |
| 2026-11-26 | A company boundary is an environment. Six controls, four roles |
| 2026-11-26 | C4: one approval for each production operation, on a written plan. Agreed, not implemented. The prompt for each `kubectl-exec` command stays live until phase 5 |
| 2026-11-26 | Pilot companies: Cryptospace and CINCEL. The other companies are unlocked |
| 2026-11-26 | Mobile work is planned last, in the host form with one logged device runner |
| 2026-11-26 | The old repository is not patched further. Recover what section 10 lists and start again |
| 2026-11-26 | The name is Recinto. It has a bootstrap and a config for each company, like Crisol |
| 2026-11-26 | One company, one top-level folder on the Mac. Applied: Cryptospace moved, five folders retired |
| 2026-11-26 | The three guard hooks of the old setup are removed |
| 2026-11-26 | The ops role is its own environment. A coder agent or the developer can summon it. The developer approves each plan |
| 2026-11-26 | Auto mode inside an environment |
| 2026-11-26 | The plan is approved (phase 0) |
| 2026-11-26 | Code lives on a data disk inside the environment. This replaces "mount, do not clone" |
| 2026-11-26 | Lima is the VM tool. The paired Orca server is the attach mode, with the SSH target as the fallback |
| 2026-11-26 | The developer or the orchestrator approves a plan. There is no narrower approver rule |
| 2026-11-26 | The repository is renamed to `Kavori/recinto` on GitHub (done). Recinto replaces its content in phase 7 |
| 2026-11-26 | The memory limit of an environment is 16 GiB by default |
| 2026-11-26 | Disk encryption for each company uses a YubiKey. Planned for version 1.1 |
| 2026-11-26 | The Mac folder of a company stays until its pass list is green in the environment. Then it is archived like the retired folders |
| 2026-11-26 | Production values do not belong in the work environment. The placement of local env files leaves out `.tfvars` files |
| 2026-11-26 | The root workspace `~/Documents/projects.nosync/_root` is the top layer. Management sessions start there |
| 2026-11-26 | The grok CLI setup comes last |
| 2026-11-26 | The main branch of each code repository has the push rule "no one". The infrastructure repositories keep "maintainers", because automation pushes there |
| 2026-11-26 | The ops agent of the first company is an Orca bot. The bot was created on this day |
| 2026-11-26 evening | The root workspace manages. C2 applies inside an environment |
| 2026-11-26 evening | The commands live in the repository under `recinto/`. Merged on 2026-11-27 |
| 2026-11-26 evening | The Mac runs an installed copy in `~/.config/recinto`. It never runs Recinto from the repository checkout |
| 2026-11-26 evening | The Orca server runs as a user service and starts with the VM. Updates are on demand with a command, not through the Orca UI, and never scheduled. Orca's own managed server over SSH, with update and rollback, is not evaluated |
| 2026-11-26 evening | The trust question is solved by trust of the main checkout of each repository. This replaces the proposal to trust the code root |
| 2026-11-26 evening | Project MCP servers are rejected by name. Only the VM-wide servers load |
| 2026-11-26 evening | Stack containers do not start with the VM. An agent starts the stack that it needs |
| 2026-11-26 evening | The memory of an environment is 6 GiB with 6 GiB of swap. This replaces 16 GiB |
| 2026-11-27 | The agent is a colleague like any other person: trusted, and protected the way a person is protected. Enforce by limitation where a limit is cheap. Add no hard blocker that does not help |
| 2026-11-27 | The only manual acts of the developer are the merge and the deploy |
| 2026-11-27 | A gap of a company's flow is closed in that flow: CI variables, CI rules, token scopes. Recinto should find it |
| 2026-11-27 | The base is generic. A company differs only because its flow differs |
| 2026-11-27 | The coder agent works on the application repositories. The ops agent works on CI and infrastructure: it reads, it runs or retries a job of a pipeline that is not on a main branch, and it writes infrastructure changes as merge requests. This replaces "ops agent: never code pushes" for infrastructure repositories only |
| 2026-11-27 | Reserved for a plan and the developer's approval: any job on a main pipeline, any cluster write, anything in the cloud account, any read of CI variables |
| 2026-11-27 | The ops agent never merges, never pushes to a main branch and never changes application code |
| 2026-11-27 | A coder agent that a coordinator started asks its coordinator with a question that starts with `OPS:`. A coder agent that a person started tells that person |
| 2026-11-27 | Only the developer approves, in the ops agent's own chat. An approval that arrives by mail is not accepted. This replaces "the developer or the orchestrator approves a plan" |
| 2026-11-27 | A company definition should list its gates: the server actions that count as merge and as deploy in its flow |
| 2026-11-27 | No separate forge identity for agents. Two fine-grained tokens of the developer's account: a coder token for the application repositories and an ops token for the whole group |
| 2026-11-27 | Accepted deviation from C4: the ops token can start a production promotion job and can push to the main branch of the infrastructure repositories. The ops agent's instructions and the developer's approval gate those two. Cluster writes keep the C4 rule |
| 2026-11-27 | C5 for forge actions: the ops agent keeps a record of every request |
| 2026-11-27 | The ops agent, version 1, stays an Orca bot on the Mac. It is not a second VM. This replaces "the ops role is its own environment" for version 1. The own environment is a later hardening step |
| 2026-11-27 | The code root is a working directory of every session in an environment |
| 2026-11-27 | Phase 3 is done for the first company, except the first build of a new VM through the bootstrap. The second company tests it |
