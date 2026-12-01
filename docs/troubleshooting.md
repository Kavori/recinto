# Troubleshooting

This page lists the messages that the Recinto commands and the sessions show, what each one means
and what to do. The example company is `acme`. Each row links to the page that has the detail.

## Messages of `recinto-bootstrap`

| Step | Message | Meaning | What to do |
|---|---|---|---|
| Any | `no definition at ...`, or `the id in ... is not acme` | The file name and the `id` in the file differ, or the file is missing | Name the file `<id>.yaml` in `~/.config/recinto/companies` |
| Any | `missing tool on the Mac: <tool>` | `yq`, `jq`, `limactl` or `orca` is not installed | Install the tool |
| Any | `the VM acme is not running` | The step needs a running VM | Run `recinto-bootstrap acme start` |
| `vm` | The step fails with no reason | The step hides the output of the start | Run `limactl start acme --tty=false` and read the output |
| `vm`, `orca`, `restart` | `<number> terminals are open` | A restart would close agent terminals | Close the terminals, or set `FORCE=1`. See [recinto-bootstrap](commands.md#recinto-bootstrap) |
| `provision` | `mcp entry <number>: ...` | An entry of the `mcp` key has a wrong name, URL or credential | Correct the definition and run the step again. See [MCP servers](environment.md#mcp-servers) |
| `provision` | `the company settings layer has the key hooks` | A settings layer has a key that Orca owns | Remove the key. See [Claude Code settings in layers](environment.md#claude-code-settings-in-layers) |
| `provision` | `the name ... looks like a secret` | A name in `session_env` has `TOKEN`, `SECRET` or `PASSWORD`, or ends with `_KEY` | Place the secret as a credential file. See [Session variables](environment.md#session-variables) |
| `provision` | `Restart needed` | `~/.profile` or the default Node version changed while the Orca server runs | Run `recinto-bootstrap acme restart`. See [When a change reaches the sessions](environment.md#when-a-change-reaches-the-sessions) |
| `orca` | `the server did not print a pairing code`, or `the Orca server does not answer` | The server was not ready | Make sure that the Orca desktop runs, and run the step again |
| `repos` | `the git token is not placed` | The coder token is not in the VM | Run the `admin` step and place the token. See [Place the secrets](setup-a-company.md#place-the-secrets) |
| `repos` | `FAILED <repository>` | A clone failed. The reason of git is below the line | See [A failed clone](commands.md#a-failed-clone) |
| `ops` | `glab is not installed in the environment` | `glab` is not in `toolchains.apt` | Add it to the definition and run the `provision` step |
| `ops` | `glab did not accept the token` | The ops token or the forge host is wrong | Place the ops token again. See [The ops login](agents.md#the-ops-login) |
| `ops` | `the ops step supports the forge kind gitlab only` | The forge of the definition is not GitLab | No ops agent for this forge in this version |

## Lines of the `check` step

| Line | Meaning | What to do |
|---|---|---|
| `provisioned  no` | The `provision` step did not run in this VM | Run `recinto-bootstrap acme provision` |
| `credentials  ... missing` | A credential file is not in the VM | Run the `admin` step and place the file. `placed` says that the file is there. It does not test the token |
| `terminals    <number> open: ...` | Sessions are open on the Orca server, for example a worker that nobody released | Close them or release the worker before a restart or a stop. See [Daily use](setup-a-company.md#9-daily-use) |
| `ops settings NOT right` | The settings file of the ops folder does not have the four variables | Run `recinto-bootstrap acme ops` |
| `ops login    missing` | The ops token is not placed | See [The ops login](agents.md#the-ops-login) |
| `ops reserved PRESENT (...)` | A reserved credential is in the login folder of the ops agent | Remove it when the approved plan is done. See [Reserved actions and reserved credentials](agents.md#reserved-actions-and-reserved-credentials) |
| `mcp ... managed file no` | The managed file of the VM does not have the server | Run the `provision` step |
| `mcp ... initialize HTTP 000` | The server gave no answer | Check the URL of the server and the network of the VM |
| `mcp ... initialize not sent` | The token file of the server is missing | Place the token. See [MCP servers](environment.md#mcp-servers) |

## Sessions

| Symptom | Meaning | What to do |
|---|---|---|
| A session does not have a new git token, a new session variable or a new default Node version | The Orca server reads `~/.profile` once, when it starts | Run `recinto-bootstrap acme restart`. See [When a change reaches the sessions](environment.md#when-a-change-reaches-the-sessions) |
| `kubectl` fails in every session | A short-lived cluster token expired | Place `kubeconfig-ro` again. See [Place the secrets](setup-a-company.md#place-the-secrets) |
| A coordinator gets the escalation `Worker is waiting on a prompt` | The worker stopped at a prompt of its agent CLI. A message does not answer it | Answer in the terminal of the worker, then start the task again. See [A worker that waits on a prompt](setup-a-company.md#a-worker-that-waits-on-a-prompt) |
| The first session on a new VM stops at the notice "Try the new fullscreen renderer?" | The settings file had no `tui` key | Answer in the terminal. The `provision` step sets a default for new environments. See [Claude Code settings in layers](environment.md#claude-code-settings-in-layers) |
| An MCP server does not connect in a session | The token is missing or wrong, or the server is down | Run `recinto-bootstrap acme check` and read the `mcp` lines |

## The Orca server version

| Message | Meaning | What to do |
|---|---|---|
| `NOT UPDATED` from `recinto-orca-sync` | The environment has open agent terminals, so the command did not restart its server | Close the terminals and run the command again, or run `FORCE=1 recinto-bootstrap acme orca`. See [recinto-orca-sync](commands.md#recinto-orca-sync) |
| `the server is <version> and the desktop is <version>, and <number> terminals are open` | The `orca` step does not update a server with open terminals | The same |
