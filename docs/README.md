# Recinto documentation

Start with the [README of the repository](../README.md). It says what Recinto is, how a developer
works with it and where its limits are.

## Guide

| Page | Contents |
|---|---|
| [Set up a Recinto environment for a new company](setup-a-company.md) | Every step in order: the forge tokens, the cluster and cloud identities, the definition, the build, the tests that prove the limits, the daily use and the known limits |

## Reference

| Page | Contents |
|---|---|
| [Recinto commands](commands.md) | The installer and the installed copy, each step of `recinto-bootstrap`, a failed clone, and `recinto-orca-sync` |
| [Inside an environment](environment.md) | Toolchains and Node versions, session variables, MCP servers, and the layers of the instructions and of the Claude Code settings |
| [Coder and ops agents](agents.md) | The two roles, the ops folder, how to start the ops agent and approve, the ops login, reserved actions and reserved credentials |
| [Troubleshooting](troubleshooting.md) | What a message means and what to do |
| [Test status](test-status.md) | What ran in a real VM and what ran with stand-ins only |

A path such as `guest/provision.sh` in these pages is relative to [`recinto/`](../recinto/README.md)
in this repository, and to `~/.config/recinto` in the installed copy.

The full plan of Recinto is not on the main branch. It is the file `docs/review/recinto.md` on the
branch `review/isolation-allow-vs-deny`.

## Diagrams

| Diagram | Image | Interactive version | Source |
|---|---|---|---|
| Architecture | [light](diagrams/recinto-architecture-light.svg), [dark](diagrams/recinto-architecture-dark.svg) | [HTML](diagrams/recinto-architecture.html) | [JSON](diagrams/recinto-architecture.json) |
| Developer flow | [light](diagrams/recinto-developer-flow-light.svg), [dark](diagrams/recinto-developer-flow-dark.svg) | [HTML](diagrams/recinto-developer-flow.html) | [JSON](diagrams/recinto-developer-flow.json) |

To change a diagram, see [diagrams/README.md](diagrams/README.md).

## Legacy

The pages in [legacy/](legacy/README.md) describe the first generation of this repository: the
isolation layer for company folders on the Mac. Recinto replaces it. The layer stays as a
fallback, so its pages stay too.

| Page | Contents |
|---|---|
| [company-isolation for Claude Code](legacy/README.md) | The threat model, the layers, the installer and the known gaps of the legacy layer |
| [Changelog](legacy/CHANGELOG.md) | The rounds of `scripts/session-fixes.py` |
| [Git, glab and repository rules in company sessions](legacy/git-in-sessions.md) | The session git config, the merge denies and the CI guard |
| [GitLab fine-grained tokens](legacy/gitlab-tokens.md) | How to create and check a token for one company |
| [Read-only kubectl in a company session](legacy/kubectl-read-only.md) | The `kubectl-ro` wrapper and the read-only cluster identity |
| [Ops role](legacy/ops-role.md) | The separate ops session of the legacy layer |
| [kubectl exec in the ops role](legacy/ops-exec.md) | Exec into one namespace as an ask |
| [Orca agent environment](legacy/orca-agent-environment.md) | Role tabs and mail between agents in the legacy layer |
