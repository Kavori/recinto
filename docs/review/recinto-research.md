# Recinto research: Orca, other ADEs and the environment layer

Date: 2026-11-26. This file holds the evidence for [recinto.md](recinto.md), sections 7, 8 and 11.

How to read the marks:

- **[V]** I checked it myself against the Orca CLI on this Mac (version 1.4.274), read-only.
- **[R]** A research pass read it in the cited source on 2026-11-26. Most sources are vendor docs,
  so capability claims are self-reported.
- **[U]** Not confirmed. An experiment in the plan settles it.

Nothing was installed, started or changed for this research.

## 1. Orca

### 1.1 Identity

- [R] Orca is `stablyai/orca`, by Stably. MIT license, free. Docs at orca.dev/docs.
  (Bundle id `com.stablyai.orca`; github.com/stablyai/orca)
- [R] Releases: 1.4.272 on 23 Nov, 1.4.273 and 1.4.274 on 24 Nov 2026. Several stable releases a
  day. (github.com/stablyai/orca/releases)
- [R] Platforms: macOS, Windows, Linux. Headless mode: `orca serve`. A phone companion in beta.
- [U] Paid tiers. No price list was found.
- [U] A Linux build for ARM. The docs do not mention it.

### 1.2 Three ways to run work outside the Mac

| | SSH target | Paired Orca server | Per-workspace recipe |
|---|---|---|---|
| What | A machine you provide | A machine that runs `orca serve` | A script that creates a fresh machine for each workspace |
| Config lives in | Desktop app, Settings > SSH | Saved from a pairing link (`orca environment add`) | `orca.yaml` in the repository, key `environmentRecipes` |
| Orca on the machine | A relay that Orca installs on first connect [R] | Orca itself, kept at the same version as the desktop [R] | Depends on the mode |
| Project setup | Desktop UI only [V] | CLI: `project setup-existing-folder --host runtime:<id> --path /abs` [V] | The recipe |
| Worktree create | `worktree create --host ssh:<id>` [V] | `worktree create --environment <name>` [V] | The "Run on" picker |
| Orchestration workers | Cannot create a worktree there [V] | `worker-start --on <server>` [V] | Not covered |
| State | No label in the docs [R] | "Remote Orca Servers are beta" [R] | Experimental, under Settings > Experimental > Cloud VM [R] |

Sources: `orca project setup-existing-folder --help`, `orca worktree create --help`,
`orca orchestration worker-start --help`, `orca skills get orchestration --reference
references/placement-and-remote.md`, orca.dev/docs/ways-to-run, orca.dev/docs/remote-servers,
orca.dev/docs/ssh.

More facts:

- [V] The help text for project setup says: "SSH targets are set up through the desktop UI because
  the desktop client owns SSH connections."
- [V] A project can be set up on several hosts. `--host` selects one when there is more than one.
- [V] `orca serve` accepts clients from localhost, LAN and Tailscale addresses. `--refuse-public`
  refuses public ones. Without `--grant-desktop-control` a paired client cannot drive the desktop,
  but "a paired client can open terminals".
- [R] The docs for remote servers ask for Tailscale on both computers. The CLI help also accepts
  localhost and LAN addresses. For a local VM the CLI text is the one that matters. [U] until E6.
- [R] `orca serve service install` writes a LaunchAgent or a systemd user unit.
- [R] Version rule: "Update Orca on both computers if the server row reports an incompatible
  protocol version."
- [V] Copies of a machine image share the pairing identity unless `ORCA_INSTANCE_ID` is set or
  `orca serve reset-identity` runs on each copy.
- [R] A recipe is read from the primary checkout only, and only for local repositories.
- [V] Documented recipe providers: Vercel Sandbox (worked example), an existing SSH host, a local
  Docker container reached over SSH on 127.0.0.1. A local VM has one sentence and no example.
- [R] Open issues on recipes: deleting one recipe workspace destroys a VM that another workspace
  uses (#42006); the agent field is disabled when "Run on" is a per-workspace environment (#47669).
- [R] Open issue on servers: an account switch on a remote server restarted about 60 Claude
  terminals (#49339).

### 1.3 Agents, accounts and what runs where

- [R] On an SSH host, agents, git worktrees and terminals run on the host. The editor and the diff
  view stay on the desktop. (orca.dev/docs/ssh)
- [R] The SSH host needs git, the agent CLI and one agent sign-in done there.
- [V] `orca account add` signs in "on this Orca host". A selection applies to the agents that
  start on that host afterwards. So each environment can have its own agent account.
- [U] An agent account for each project on one host. No flag was found.
- [V] The guide warns against copying a host agent home into an environment: sqlite state, hook
  approvals and caches break.
- [R] "A worker on another machine has that machine's checkout, credentials and agents, not yours."

### 1.4 Local features with remote work

- [R] The Ports tab forwards listening ports of an SSH worktree's host.
- [R] Pages of a paired server render in the desktop browser, with the network through the server.
- [V] Simulator commands "drive devices on the host that runs the Orca runtime. Simulators need
  that host to be a Mac, so a Linux `orca serve` or SSH host can drive only Android devices."
- [U] A remote agent that drives the iOS Simulator of the Mac.

### 1.5 Isolation features of Orca itself

- [R] No agent sandbox, no secret store for each project, no network policy. The docs say a bot
  runs "as you, as far as its permission allows".
- [R] Permission modes Manual, Auto and Yolo, and folder trust for each repository.
- [R] Tool approvals can be answered from the phone app.
- [V] `terminal send` with text and Enter in one call is refused while a permission menu shows.
  Two separate calls pass. Orca does not stop an outside process from answering a prompt.
- [R] `orca search` covers one host for each query and is off until a person turns it on.
- [V] Process and memory caps for each terminal exist on Linux only, off by default.

### 1.6 Config

- [R] `orca.yaml` keys: `scripts` (`setup`, `archive`), `setupAgentStartupPolicy`, `issueCommand`,
  `defaultTabs`, `environmentRecipes`, `worktree.sharedDirectories`.
- [R] `.worktreeinclude` copies gitignored files such as `.env` into new worktrees.
- [R] `orca.yaml` is committed, so a team shares it through git.

### 1.7 What this means for Recinto

- Orca is strong where Recinto needs an ADE: any agent CLI, a full CLI, supervised workers, three
  remote mechanisms and simulator control.
- Orca gives no isolation. The environment layer must provide it.
- The SSH target is the stable attach, with two limits: setup in the UI, and no worktree creation
  by orchestration.
- The paired server removes both limits and adds two costs: beta state, and a version that must
  follow the desktop.
- Recipes do not fit a persistent environment for each company.

## 2. Other ADEs

Source for this section: one research pass over vendor docs and repositories, all [R].

| Tool | Other agent CLIs | Where agents run | Outside automation | Isolation | Fit |
|---|---|---|---|---|---|
| Orca | Any, grok listed | Local, SSH, paired server, recipe | Full CLI, experimental orchestration | None built in | Best overall |
| Paradev (Superset until Oct 2026) | Any, grok preset | Local, vendor cloud that clones through a GitHub App, own Linux server | CLI, SDK, MCP | Secrets and credential injection in the vendor cloud only | Closest alternative |
| Emdash | 35 detected CLIs | Local, SSH host | Cron automations only | Project env variables | No CLI for a bot |
| Sculptor (Imbue) | Terminal agents | One Docker container for each agent, repository cloned in | None | Container boundary | Research preview |
| Paseo | Several, custom binaries | Local daemon, remote daemon | CLI with `permit allow/deny` | None documented | Early stage, AGPL |
| cmux | Any terminal agent | Local, `cmux ssh` | CLI and socket | None | No worktree management, macOS only |
| Warp | Third-party CLIs locally | Local panes, vendor cloud | Cloud agents only | Cloud audit trail | Cloud centered |
| Claude Code desktop and web | Claude only | Local, SSH, Anthropic cloud | `claude --cloud` | Network levels and secrets in the cloud | No grok |

Dropped:

- Conductor: acquired by Meta on 2026-11-04, sign-ups closed, the Mac app ends in early 2027.
- Vibe Kanban: sunsetting. Crystal: deprecated in February 2026. Terragon: shut down in January
  2026 (one secondary source).
- Codex app, Cursor, Antigravity, Kiro, Amp, Factory, Devin: built around their own agent.
- Zed: an editor with no outside scripting.

Verdict of the research, which I share: no tool is clearly better than Orca, and no tool in the
category ships local isolation for each company. A switch to Paradev would cost the bot
integration, the `worker_done` and `ask` protocol, and the simulator commands.

What would change the verdict:

- Orca cannot work inside a VM with a mounted folder (E4 to E6 in the plan).
- Paradev ships local sandboxed workspaces.
- Orca removes or breaks the remote features.

## 3. The environment layer

All [R], from vendor docs. Config sketches are not tested.

| Option | Boundary | One folder at the same path | SSH endpoint | Docker inside | Cost and idle | Credentials | Network policy | Config | License |
|---|---|---|---|---|---|---|---|---|---|
| Lima | Own kernel | Yes, virtiofs. inotify is experimental | Yes, 127.0.0.1 and a port | Yes, `docker-rootful` template | Default 4 CPU, 4 GiB, reserved | You inject. Agent forwarding off | None | One YAML | Open source, CNCF incubating, 2.3.0 |
| Colima | Lima wrapper | Profile YAML | Through Lima | Yes | Default 2 CPU, 2 GiB | As Lima | None | Profile YAML | MIT |
| OrbStack isolated machine | Shared kernel, "not a full security boundary" | Yes, `--mount` | localhost:32222 | Not confirmed | Dynamic memory, low idle CPU | Agent forwarding off | Blocks host and peers, not the internet | Commands | $8 for each user each month |
| Docker Sandboxes (`sbx`) | MicroVM for each sandbox | Yes, same absolute path | `ssh <name>.sbx` | Private daemon | Stops with no sessions | A host proxy injects. Values never enter the VM | Deny by default, allowlist | Commands, kits | Free locally, sign-in needed |
| Apple `container` machines | VM for each machine | Whole home only | Not documented | Not confirmed | Half of host memory by default | Forwards the host SSH agent | None | Commands | 1.7.1 |
| Dev Containers, DevPod | Container on a shared engine | Bind mount | `sshd` feature | docker-in-docker | Low | Env | None | `devcontainer.json` | Open spec |
| Coder | Workspace and a control plane | Not confirmed | Not confirmed | From a template | Server overhead | Template | Agent Firewall, paid | Templates | AGPL core |
| Ona, Daytona, Codespaces, cloud sandboxes | Remote | No, they clone | Varies | Yes | Usage billed | Platform secrets | Varies | Varies | Varies |
| A macOS user and SSH to localhost | OS user, same kernel | Shared by permissions | Yes | No own engine | None | Own keychain, locked in SSH sessions | None | Scripts | Built in |

Notes:

- Docker documents the Orca connection: "Orca has no dedicated Docker Sandboxes integration: it
  treats the sandbox as an ordinary SSH host, installs a small relay inside it." The steps are an
  SSH target with host `<name>.sbx` and user `_default_user_`. One stated limit: on Linux the
  relay "compiles from source, and that build needs a C++ compiler".
  (docs.docker.com/ai/sandboxes/integrations/orca)
- Docker Sandboxes had two reported escapes in 2026, both fixed (an earlier research pass).
- A macOS user account: Homebrew gives "no security guarantees" when other users can write its
  prefix, and keychain-backed sign-ins fail over SSH until the keychain is unlocked.
- No rigorous benchmark of mount speed was found. E2 and E3 in the plan measure it here.

Sketch for the first experiment, not tested:

```yaml
# limactl start --name cryptospace cryptospace.yaml   (images from template:docker-rootful)
vmType: vz
cpus: 4
memory: 8GiB
mounts:
  - location: /path/to/the/company/folder
    writable: true
mountInotify: true
ssh: {localPort: 60022, forwardAgent: false}
networkOpts: {hostLoopback: false}
```

## 4. The mobile gap

All [R].

- Apple caps macOS guests at two on one host, by the framework and by the license. Linux guests
  have no cap.
- A macOS guest does not support nested virtualization, so it cannot run an Android emulator or a
  Docker VM.
- A macOS VM is usable from 2 cores and 4 GB for light work. Plan about 8 GB and 60 GB of disk
  with Xcode.
- Apple Account sign-in in a VM needs macOS 15 or later on host and guest. [U] Xcode account
  sign-in in a VM.
- Tools: Tart (Xcode images), Lume. Agent control: XcodeBuildMCP (simulator build, test, log
  capture), and `xcrun mcpbridge` in Xcode 26.3 or later with a permission dialog for each agent
  process. No tool with built-in audit logging was found.

Conclusion: a macOS VM for each company is not realistic on a 36 GB laptop. One shared device
runner on the host, which logs every call, is the practical answer.

## 5. Main sources

Orca:

- github.com/stablyai/orca, github.com/stablyai/orca/releases
- orca.dev/docs: ways-to-run, ssh, remote-servers, cli/overview, cli/orchestration, settings,
  mobile, model/worktrees, browser/overview, bots/security
- On this Mac: `orca --help`, the help of each command named above, and the bundled guides
  `orca-cli`, `orchestration`, `orca-per-workspace-env`, `orca-emulator`

Other ADEs:

- paradev.com, docs.paradev.com (cloud-workspaces, bring-your-own-cloud, cli-reference)
- github.com/generalaction/emdash, emdash.com/docs
- github.com/imbue-ai/sculptor, imbue.com/blog/containers
- paseo.sh/docs/cli, github.com/manaflow-ai/cmux, docs.warp.dev
- code.claude.com/docs/en (desktop, cloud-environments, self-hosted-environments)

Environment layer:

- lima-vm.io/docs (config/mount, usage/ssh, examples/ai, examples/containers/docker)
- docs.docker.com/ai/sandboxes (architecture, security, usage, integrations/orca, faq)
- docs.orbstack.dev/machines (isolated, ssh)
- github.com/apple/container, tart.run, docs.podman.io
- coder.com/docs/ai-coder/agent-firewall

Mobile:

- developer.apple.com/forums (threads 827663 and 845455), support.apple.com/en-gb/120468
- github.com/getsentry/XcodeBuildMCP
