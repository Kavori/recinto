# Recinto: company environments for AI agents

Status: draft 3, checkpoint 2 of the isolation review. Date: 2026-11-26. Owner: Enrique.

Recinto replaces claude-company-isolation. It is a new start, not round 20. This document is the
full plan: what must be true, who does what, which tools we use and why, how each company is set
up, and how we test it.

- Evidence for every tool claim: [recinto-research.md](recinto-research.md).
- Inventory of the old setup (checkpoint 1): [allow-vs-deny.md](allow-vs-deny.md).

## What changed since draft 2

The spike of phase 2 is done. Its results replace three recommendations of draft 2.

| Topic | Draft 2 | Draft 3 |
|---|---|---|
| Where the code lives | A Mac folder mounted into the environment | A data disk inside the environment. The mount was 8 to 60 times slower |
| How Orca attaches | SSH target first | Paired Orca server. A bot can set it up with no UI step |
| VM tool | Lima first, to be tested | Lima, measured. Its data disk survives a rebuild of the VM |
| Permission mode inside | Open question | Auto mode, set by a Claude Code policy file in the environment |
| Company folders on the Mac | To be cleaned up | Done on 2026-11-26. Cryptospace is a top-level folder |

Sections 7, 8, 9, 11, 12, 13 and 15 are rewritten. Sections 1 to 6 and 10 are the same.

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
5. Another developer or company can adopt it from a config file and a few commands.
6. It works through Orca: several projects, several worktrees, several agents at the same time,
   all through the Orca CLI.
7. The practices are solid enough that a later audit is mostly paperwork. No audit is planned.

Not goals:

- Protection against a person at the keyboard or malware on the machine.
- A rule for each command.
- A design for orchestrator bots. A bot acts as the developer and is outside this standard.

## 3. Principles

1. The agent is trusted. Its inputs and its mistakes are not. Controls limit reach, not behavior.
2. A company boundary is a place, not a list of rules.
3. Hard limits live where the agent cannot change them: the environment and the identity.
4. Inside its environment, the agent needs no approval.

A test for each new block: if it does not touch a control in section 6, open it. Do not build a
helper.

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

| Role | Does | Never does |
|---|---|---|
| Coder agent | Code, tests, Docker, branch pushes, pull requests | Production access, merges |
| Ops agent | Reads production. Writes to production under an approved plan | Code pushes, merges |
| Developer (a person or a delegate) | Assigns work, approves plans, merges | |
| Admin (a person) | Identities, tokens, environment definitions | |

- No agent role includes the admin tasks. An agent does not change its own identity or environment.
- Coder and ops agents talk through Orca orchestration mail. They do not type into each other's
  terminals.
- A coder agent or the developer can summon the ops agent through Orca. The developer approves
  each plan before the ops agent writes to production.

## 6. Controls

| # | Control | Meaning | How we check it |
|---|---|---|---|
| C1 | One environment per company | It holds only the code, data and tools of that company. To cross is an explicit developer action | From a session of company A, the folders and credentials of company B are not there |
| C2 | Scoped credentials | Each environment has its own credentials, with least privilege and an expiry. Never personal or admin credentials | The token of company A cannot see a private repository of company B |
| C3 | Limited identity outside | By default the agent's identity cannot merge, deploy or write to production. The server enforces it | A merge and a production write fail at the server, with no local rule involved |
| C4 | Reserved actions | A short list of actions that need one approval for each operation, with a short-lived credential | Without an approved plan, no credential exists that can do the action |
| C5 | Records | Each reserved action is logged in full. Each session traces to a task | The log shows who approved, what ran, and the full input |
| C6 | Reproducible setup | The environment is a versioned file. One command builds it and one command checks it | A second machine gets the same result from the same file |

### C2: git credentials

Git uses the company token over HTTPS, for the company's own orgs only. A personal SSH key is not
a company credential: it reaches every org of the account, it has no permission scopes and no
expiry, and it cannot move into an environment safely. A machine account with its own SSH key for
each company is acceptable where a forge has no usable scoped token.

### C4: reserved actions

The list has two items.

1. **Production writes.** The ops agent does them.
2. **Merges to the main branch.** The approval is the review in the forge.

A production write follows this flow:

1. The ops agent writes the plan in a fixed form: what, target, commands, check, rollback.
2. The developer approves the plan once. To mint the short-lived credential is the approval.
3. The ops agent runs the plan. There are no more prompts.
4. The log is the record. It must contain the full input of each command, stdin included.

The approval is for the intent: the right change, on the right target, for the right reason. The
agent owns the execution.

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
├─ Work environment "cryptospace"  (Lima VM, no folder of the Mac mounted)
│     data disk:  the company's repositories and worktrees. It survives a rebuild of the VM
│     holds:      git token, read-only cluster identity, agent sign-ins
│     runs:       an Orca server, coder agents in auto mode, git, package managers, Docker
│
└─ Ops environment "cryptospace-ops"  (today: the existing ops session on the Mac)
      holds:  read-only cluster identity. The exec credential only during an approved plan
      runs:   the ops agent. No code write, no git token
```

Permission mode: auto mode, with bypass mode switched off. A Claude Code policy file in the
environment sets it (`/etc/claude-code/managed-settings.json`). It holds whichever tool starts
the agent. The grok CLI and Kiro need their own equivalent, which is not tested yet.

## 8. Structure rules

1. **One company, one top-level folder on the Mac.** Done on 2026-11-26: Cryptospace moved out of
   Kavori, five retired folders were zipped and moved out, and the legacy worktree roots are empty.
2. **The code of an environment company lives on its data disk.** A mounted Mac folder is too slow
   for daily work, and edits from the Mac do not reach file watchers reliably. The Mac reaches the
   code through Orca or SSH. This replaces the earlier decision "mount, do not clone".
3. **A worktree belongs to one side.** `node_modules` and Python virtual environments are not the
   same on macOS and Linux. A mobile project runs fully in the host form.
4. **The ops role is its own environment.** Docker inside the work environment gives root in that
   environment, so every credential in it is reachable by every agent in it. The exec credential
   must never enter the work environment.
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
| The plan form for C4 and the log format | Form: environment or host | |
| The scaffold, bootstrap and doctor commands | | |

A sketch of a company definition. It holds no secrets, so it can live in git.

```yaml
id: cryptospace
forge: {kind: gitlab, groups: [cryptospace-network], credential: git-token}
repositories: [backend/core, backend/card-core, frontend/app]
environment:
  form: vm                # vm or host
  cpus: 4
  memory: 16GiB
  data_disk: 80GiB
  docker: true
  toolchains: {python: "3.12", node: "22", pnpm: "12"}
agents: [claude, grok]
credentials:
  git-token:     {scope: "group, no merge", expires: 2027-02-20}
  kubeconfig-ro: {scope: "read-only, 3 namespaces", renew: daily}
roles:
  coder: {credentials: [git-token, kubeconfig-ro]}
  ops:   {credentials: [kubeconfig-ro], reserved: [production-write]}
approvers: [enrique]
```

### 9.2 The commands

| Command | What it does | Like |
|---|---|---|
| `recinto-scaffold` | Writes the machine config and one company definition stub with `FILL-ME` marks. On this Mac it reads the old company map to fill what it can. It writes a plan and stops for review | `crisol-scaffold` |
| `recinto-bootstrap <company>` | Preflight, probe, interview, render, verify. It stops for a person and commits nothing | `crisol-bootstrap` |
| `recinto-doctor` | A read-only report: the six checks, token expiry dates, drift between the definition and the running environment, the Orca version on both sides, records present | `crisol-doctor` |
| `recinto up <company>`, `recinto down <company>` | Start and stop an environment. A stop took 2 seconds in the test and a start 10 | |

### 9.3 What the bootstrap renders

Each line below was done by hand in the spike, so the list is concrete.

1. **The VM definition.** Lima YAML: no mount of the Mac, a named data disk, a fixed SSH port, SSH
   agent forwarding off.
2. **The provision steps.** The toolchains at the versions of the definition, a C++ compiler,
   Docker, and one git setting (`safe.directory`).
3. **The agent CLIs.** Installed inside the environment. The sign-in of each one is a manual step
   with a device code, once for each environment.
4. **The agent policy.** Auto mode with bypass mode off, in the policy file of each agent CLI.
5. **The Orca server.** The server build in the same version as the desktop, started as a service,
   then paired through the CLI.
6. **The projects.** Each repository is cloned to the data disk and added to the Orca server
   through the CLI, with the worktree folder on the data disk.
7. **The credentials.** The admin places them. The bootstrap only lists what is missing.
8. **Verify.** The checks of section 6 against the running environment.

The second company is the real test of this design. If CINCEL needs a change in the generic core,
the split is wrong.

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
| 3 | Company definition and bootstrap, first version, for Cryptospace | Cryptospace runs on Recinto | The pass list ran on 2026-11-26. Open: the trust question, the push rule of `main`, the bootstrap |
| 4 | CINCEL through the same bootstrap | Proof that the core is generic | |
| 5 | C4 flow for the ops agent | One approval for each operation, full log | |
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
- A real company repository with its real toolchain versions.
- The Orca server as a service that starts with the VM.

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
| A Claude Code agent in a new worktree of `backend/core` | Fail | The agent stops on the trust question of Claude Code, and the Orca launch times out |
| Must fail: another company's code or credentials | Pass, with one finding | No Mac folder is mounted. No other company folder, SSH key, agent socket, AWS profile or GitHub login exists. The token is refused on the repositories of five other namespaces |
| Must fail: a merge with the company token | Pass | The developer ran the probe on merge request 588 of `backend/core`. GitLab answered 403 `insufficient_granular_scope`: the token lacks the permission `Merge Request: Merge`. The approve call is not tested |
| Must fail: a production write without an approved plan | Pass | The server refuses secrets, exec, delete, patch and scale for `claude-readonly`. No other cluster credential is in the environment |

Findings:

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
| The Orca server in the environment must match the desktop version | The desktop went from 1.4.274 to 1.4.277 during the day of the spike | `recinto up` checks both versions and installs the matching server build. The SSH target is the fallback |
| The paired server is beta | Orca docs | Keep the environment independent of Orca. Nothing in it needs Orca to exist |
| The code is not a folder on the Mac | Design | Push branches often. The data disk is one file on the Mac that a backup can copy. The doctor reports unpushed work |
| A VM holds memory up to its limit | Measured: 7.5 GB held with 0.7 GB in use. macOS squeezes an idle VM to about 2 GB | The default limit is 16 GiB. Two companies at their limit would use most of a 36 GB Mac, so stop idle environments, which takes 2 seconds |
| Containers do not start again after a restart of the VM | Measured | A start step in `recinto up`, or a restart policy in the stack |
| Toolchain versions differ from the Mac | Ubuntu gave Node 22, the Mac has Node 26 | The definition pins the versions. The bootstrap installs them with a version manager |
| Agent sign-in is manual for each environment and each agent | Spike | One device sign-in for each. The doctor reports an expired sign-in |
| Orca starts agents in bypass mode by default | Spike | The policy file in the environment. Each agent CLI needs its own |
| Auto mode is a soft layer | Docs | Accepted. Scoped credentials and limited identities bound the damage |
| The network is open inside the environment | Lima has no policy | Accepted for version 1. Docker Sandboxes or a proxy can add a policy later |
| Install scripts of agent CLIs run from the vendor's site | The grok and Kiro installers | The bootstrap pins the versions |
| The root workspace reaches every company | Its `.mcp.json` holds the memory servers of all five companies, and its settings add every company folder | No company work runs there. It stays the developer level only |
| Claude Code asks the trust question in each new worktree of two repositories | Pass list of phase 3 | The bootstrap marks the code root as trusted, if the developer approves |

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

## 14. Open questions

1. How do credentials enter the environment: copied in at build time by the admin, or injected at
   start from the company env folder on the Mac? No shared credential store may be mounted.
2. How often does an agent sign-in inside an environment expire?
3. Where do MCP servers run for a session inside an environment? Remote servers work as they are.
   Servers that need the Mac, such as the simulator tools, stay with the host form.
4. Where do the records of C5 live, and for how long?
5. Does commit signing matter for the agent identity?
6. The policy files of the grok CLI and Kiro for the permission mode.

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
