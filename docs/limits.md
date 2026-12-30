# Limits of the isolation

Recinto separates the work of one company from the computer and from the work of other companies.
It lowers the damage of a mistake. It is not a sandbox for hostile code. This page lists what stays
open, so that you can decide whether that is enough for you.

The facts about Recinto come from the scripts in [`recinto/`](../recinto/README.md). The facts about
Lima come from its documentation, read on 2026-12-30, and from the defaults that Lima 2.3.2 prints.

## What the VM separates

- The `vm` step creates the VM with `--mount-none`, so no folder of the computer is mounted in it.
- The step turns off SSH agent forwarding, so the SSH keys of the computer stay on the computer.
- Each company has its own VM, its own data disk and its own credential files.

These settings separate files. They do not separate the network.

## The network

### Outbound traffic is open

Recinto sets no firewall and no list of allowed hosts. An agent, or a program that it runs, can send
code and credentials to any address that the VM can reach. A text that tricks an agent can cause
that too.

### The VM can reach services on the computer

Recinto uses the default network of Lima. In that network, `host.lima.internal` leads to the loopback
address of the computer. Lima says that
[this includes services that listen only on `127.0.0.1`](https://lima-vm.io/docs/config/network/user/).
A development database or a local web server on the computer is an example.

Lima 2.3 and later has the setting `networkOpts.hostLoopback: false`, which blocks this access.
Recinto does not set `hostLoopback` today, so the access is open. Nobody has tested Recinto with the
setting. Lima also says that, with the setting, a service that listens on all interfaces of the
computer stays reachable through the LAN address of the computer.

### The VM can reach other networks of the computer

The VM can open connections to other hosts. That can include your local network, and a VPN that is
active on the computer. This has not been tested.

### A port of the VM can appear on the computer

Lima [forwards the ports of a VM to the computer](https://lima-vm.io/docs/config/port/) automatically.
A program in the VM that opens a port can appear on `127.0.0.1` of the computer. Do not trust a page on
`127.0.0.1` only because of its address.

The Lima template also forwards the Docker socket of the VM to the file `sock/docker.sock` in the folder
of the VM on the computer. A program on the computer that opens this file controls Docker in the VM.
This comes from the template. It has not been tested with Recinto.

### The proxy settings of the computer go into the VM

By default, Lima copies the proxy variables of the terminal that starts the VM into the VM. The setting
is `propagateProxyEnv`, and Recinto does not change it. A proxy address can contain a password, and an
agent can then read it. This comes from the defaults of Lima. It has not been tested with Recinto.

### One VM can possibly reach another

With the access to the loopback address, a program in one VM can possibly reach a port that Lima
forwards from another VM. That includes the Orca server of another company. This conclusion comes from
the documentation. It has not been tested.

### The Orca server listens on all interfaces of the VM

`guest/orca-server.sh` starts the server with `--bind 0.0.0.0`, on the port `orca_server_port` of the
definition. The desktop connects through `127.0.0.1` of the computer. A client needs the pairing code
of the server. The server writes that code to its service log, and the VM user can read the log. So
an agent in the VM can read the pairing code of its own environment.

The Orca desktop is paired with a server that the agent user controls. Nobody has tested what a
hostile server can do to the desktop.

## The agent user inside the VM

- **The user has `sudo` with no password.** This is the default of Lima, and the `provision` step
  needs it. The user also controls Docker.
- **The policy files are therefore soft.** Claude Code reads its managed policy and the managed list
  of MCP servers from `/etc/claude-code`. The files belong to root, but the agent user can change
  them with `sudo`.
- **Both roles are the same Linux user.** A shell command of a coder agent can open the files of the
  ops agent, with its login. Recinto writes deny rules, and Claude Code applies them to its file tools.
  They do not stop a program that a shell command starts. See
  [The deny rule on the login folder](agents.md#the-deny-rule-on-the-login-folder).
- **An agent can read each credential that you place.** The files have mode 600 and belong to the
  agent user. The shell also exports the git token as a variable. Recinto adds no encryption to the
  data disk or to these files.
- **Agents run in auto mode.** Claude Code then asks for few approvals. Its classifier can still block
  an action, and after repeated blocks
  [Claude Code asks you again](https://code.claude.com/docs/en/permission-modes). Do not use the
  classifier as a limit.
- **Each checkout is trusted.** The `repos` step marks each repository of the definition as trusted,
  so Claude Code asks no trust question there. Add only repositories that you trust.

## The tokens

A token can do what GitHub or GitLab allows it to do. Recinto places a token, and it does not check
or reduce its permissions. The permissions and the account of the token, and the settings of GitHub or
GitLab, decide whether an agent can merge or start CI. An agent can also use a token of the other role,
because both roles are the same Linux user. See [What stops a merge and a CI run](merge-and-ci.md).

A cloud identity in the environment gives its whole reach to every agent that gets it. See
[The cloud account](setup-a-company.md#the-cloud-account).

## The instructions

The role files tell an agent what to do and what to never do. The ops approval is one of these
instructions. No program checks it. When a credential in the VM can do a reserved action, only the
instruction stops the agent.

## The software that Recinto installs

- The `provision` step downloads software from the internet. For Go, `nvm` and the Orca server, a
  script compares a SHA-256 checksum before the installation.
- The checksums of Go and of the Orca server come from the same site as the download. They find a
  damaged file. They do not find a site that an attacker controls.
- The Recinto scripts compare no checksum for Claude Code, pnpm, yarn, bun, `kubectl`, the AWS CLI, the
  `pipx` packages and the extra Python versions.
- The Lima template installs Docker. It runs the script of `get.docker.com` with no checksum.
- Claude Code has no fixed version. The step installs the newest version when none is there.

## What has not been tested

- An attack on the isolation: from a VM to the computer, or from a VM to another VM.
- A program or an agent that tries to break out on purpose.
- The environment with `networkOpts.hostLoopback: false`, or with a firewall.
- The coder role with GitHub, as far as the records of this repository show.
- Most of the rules in [What stops a merge and a CI run](merge-and-ci.md).

[Test status](test-status.md) says what ran. This repository has no automated test of the tool.

## Reduce the risk

- Use Recinto against accidents, not against an attacker.
- Give each token and each cloud identity the smallest reach. Let them expire.
- Protect the main branch and the deploy on the side of GitHub or GitLab, and use a separate account for
  each token of an agent.
- Stop a VM that you do not use: `limactl stop <id>`.
- Do not run a service with private data on the loopback address of the computer while a VM runs.
