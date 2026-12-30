# Recinto documentation

Start with the [README of the repository](../README.md). It says what Recinto is, how an engineer
works with it and where its limits are.

## Guide

| Page | Contents |
|---|---|
| [Set up a Recinto environment for a new company](setup-a-company.md) | Every step in order: the GitHub or GitLab tokens, the cluster and cloud identities, the definition, the build, tests of some of the limits, and the daily use |
| [Create and check the GitLab tokens](gitlab-tokens.md) | How to create the coder token and the ops token, and how to check what a token can read |
| [Create a read-only cluster identity](cluster-read-only.md) | A read-only service account, its kubeconfig, and the check of its reach |

## Security

| Page | Contents |
|---|---|
| [Limits of the isolation](limits.md) | What the VM separates and what stays open: the network, `sudo`, the credentials and the instructions |
| [What stops a merge and a CI run](merge-and-ci.md) | What Recinto enforces and what the settings of GitHub or GitLab enforce, with sources |

## Reference

| Page | Contents |
|---|---|
| [Recinto commands](commands.md) | The installer and the installed copy, each step of `recinto-bootstrap`, a failed clone, and `recinto-orca-sync` |
| [Inside an environment](environment.md) | Toolchains and Node versions, session variables, MCP servers, and the layers of the instructions and of the Claude Code settings |
| [Coder and ops agents](agents.md) | The two roles, the ops folder, how to start the ops agent and approve, the ops login, reserved actions and reserved credentials |
| [Troubleshooting](troubleshooting.md) | What a message means and what to do |
| [Test status](test-status.md) | What is supported, what was tested and what was not |

A path such as `guest/provision.sh` in these pages is relative to [`recinto/`](../recinto/README.md)
in this repository, and to `~/.config/recinto` in the installed copy.

## Diagrams

| Diagram | Image | Interactive version | Source |
|---|---|---|---|
| Architecture | [light](diagrams/recinto-architecture-light.svg), [dark](diagrams/recinto-architecture-dark.svg) | [HTML](diagrams/recinto-architecture.html) | [JSON](diagrams/recinto-architecture.json) |
| Engineer flow | [light](diagrams/recinto-engineer-flow-light.svg), [dark](diagrams/recinto-engineer-flow-dark.svg) | [HTML](diagrams/recinto-engineer-flow.html) | [JSON](diagrams/recinto-engineer-flow.json) |

To change a diagram, see [diagrams/README.md](diagrams/README.md).
