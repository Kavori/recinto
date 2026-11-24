# KHQ MCP in company sessions

KHQ is shared across companies by design. Isolated Claude Code sessions load it from the
company MCP allowlist: the generated `~/.config/company-isolation/<co>/mcp.json`, or, on a
hand-built install, `~/.claude/shared-mcp/<co>.json` passed next to the company `.mcp.json`
with `--mcp-config` and `--strict-mcp-config`.

## What a working client looks like

The MCP URL is `https://mcp.kavorihq.com/mcp`. Auth is a pass-through Bearer. The MCP
process does not pick a tenant and does not forward `X-Tenant-ID`. Each tool call sends
the same `Authorization` header to the API, and the API binds tenancy from the token.

Use a long-lived **agent token** (`khq_ag_…`), minted with `khqctl tokens create` while the
CLI context is the tenant that owns the boards. The tenant is stored on the token record at
mint time. A login JWT also carries `tid`, but those expire in about 24 hours and are a
poor fit for MCP config.

Put that token in the khq entry's `headers.Authorization` (`Bearer …`). A single Kavori-tenant
agent token can reach every board in that tenant. Per-company tokens (one mint per tenant, or
a tighter server-side scope) would narrow the shared-by-design cross-company path; they are
not required for the 404 issue below.

The board key is a **required tool argument** (`project` on `khqctl_tasks_search` /
`khqctl_tasks_create`), not an MCP header. Repo `CLAUDE.md` / `AGENTS.md` snippets name the
key (and usually "tenant Kavori"). Company folder names are not keys.

| Isolation company (folder) | KHQ board key | Notes |
|---|---|---|
| `cryptospace` | `crypto-space` | Not `cryptospace`. |
| `kavori` | `kavori` | Product repos on this board. Spinoffs have their own keys (`flowbet`, `easy-meat`, `krypto-pay`, `aula-en-lazos`, …). |
| `cincel` | `cincel` | Same Kavori tenant in current dogfood. |
| `itg` | `itg` | Same Kavori tenant in current dogfood. |
| `personal` | `enrique-personal` | Same Kavori tenant in current dogfood. |
| `bellwether` | `bellwether` | Same pattern if that board is still used. |

Confirm a key on the board or in the repo snippet before inventing one.

## The 404 that looks like a missing tenant

`khqctl` builds the MCP `ApiClient` without a `tenant_id`, so every API 404 is wrapped as:

```
API error 404: <backend message> — resource not found in tenant (none)
(wrong tenant/context? current context: (unset), see `khqctl config current-context`)
```

"Tenant (none)" / "context: (unset)" is that hint. It is not proof that the MCP header or
agent token lacks a tenant. Typical real backend messages:

* `proyecto no encontrado` — `project` was the folder name or some other wrong key
  (`cryptospace` instead of `crypto-space`).
* `tarea no encontrada` — `khqctl_tasks_show` (and move / threads) need the task **UUID**.
  A board ref such as `crypto-space-179` 404s. Search with `q` set to the ref, then show
  the `id` from the hit.

`GET /tasks/{id}` does not resolve refs. The `khq-work` skill already says: if a ref is
known, search that ref first.

A 401 `no_tenant` / "token sin tenant" would mean the agent token was minted with an empty
tenant (or is not an agent token). That is a different error. Mint a new `khq_ag_` token
in the right tenant; do not paste a short-lived login JWT into the MCP entry.

## Config shape

In `shared_mcp_servers` (or the hand-built shared-mcp file):

```json
"khq": {
  "type": "http",
  "url": "https://mcp.kavorihq.com/mcp",
  "headers": {
    "Authorization": "Bearer khq_ag_…"
  }
}
```

Do not expect an `X-Tenant-ID` or project header on this entry to change tenancy: the MCP
server only forwards the Bearer token. Keep tokens out of git and out of transcripts.
