# Set up a Recinto environment for a new company

This guide takes an admin from nothing to a working environment for one company, in order. The
example company is `acme` with the group `acme-group`. The reference pages are
[Recinto commands](commands.md), [Inside an environment](environment.md) and
[Coder and ops agents](agents.md).

## 1. What you get

- One Lima VM for the company, with its own data disk. No folder of the computer is mounted in it.
- The code, the toolchains, the agent CLIs and an Orca server run inside that VM.
- The Orca desktop on the computer pairs with that server. You work from the desktop.
- Coder agents work in the application repositories: code, tests, branches and merge requests.
- One ops agent works in the ops folder: CI jobs, the infrastructure repositories, and reads of
  the cluster and the cloud account.
- Each role has its own token. The permissions and the account of the token, and the rules on the main
  branch, are the hard limits. You set them. Both roles are the same Linux user, so an agent can open the
  token of the other role.
- The company memory and the task board reach the agents as MCP servers.
- The agents have the instruction not to merge, and not to deploy without your approval. Recinto does not
  enforce this. To make the merge limit hard, do the steps for
  [GitLab](merge-and-ci.md#gitlab) or [GitHub](merge-and-ci.md#github). By default, GitLab lets a
  Maintainer push to a protected branch.
- Two acts belong to you, the engineer: the merge to a main branch and the deploy.
- A definition in YAML tells the commands what to build. Put no secrets in it.

## 2. Before you start

Install on the computer:

- [Lima](https://lima-vm.io/docs/) 2.0 or later (`limactl`).
- The [Orca](https://github.com/stablyai/orca) desktop with its `orca` CLI. The desktop must run,
  because the `orca` step reads its version and pairs with it.
- `jq` and the [`yq` of mikefarah](https://github.com/mikefarah/yq). `recinto-bootstrap` stops when a
  tool is missing. `pbpaste` and `pbcopy` are part of macOS.
- Optional: `glab` or `gh`, for your own checks. No Recinto command on the computer uses it. Inside the
  VM, the CLI comes from `environment.toolchains.apt`.

Have these accounts:

- Your GitHub or GitLab account, the sign-in of each agent, and one token for each MCP server.
- The cluster login: a token in a kubeconfig, or a login through a cloud CLI. See section 4. For the
  second form you need the AWS CLI in the VM (`environment.toolchains.awscli`) and the variables of
  `environment.session_env`.
- The cloud identities: one for every agent, one for the ops agent only, or none. See section 4.

Find out about the company:

- **Application repositories.** Their paths below the forge group go in `repositories`.
- **Infrastructure repositories.** Their path prefixes below the forge group go in `ops.repositories`.
  The list can be empty: the ops agent then reads CI and the cluster, and changes no repository.
- **The tools of the repositories.** Read each `.nvmrc` and each `engines` entry for the Node versions,
  and find the package managers: pnpm, yarn 1, bun. They go in `environment.toolchains`. `nvm` installs
  the Node versions inside the VM.
- **The gates.** Which server action is the merge, and which is the deploy. For example: the merge of a
  merge request to `main`, and a manual job on a pipeline of `main`.

Decide for the computer:

- **Two free ports**, one for `ssh_port` and one for `orca_server_port`. No other environment on the
  computer uses them.
- **Memory.** Plan 6 GiB for each environment, and count the environments that run at the same time.

## 3. GitHub or GitLab

Create two fine-grained tokens. The permission names are those of GitLab.
[Create and check the GitLab tokens](gitlab-tokens.md) has the steps.

The `ops` step supports the forge kind `gitlab` only. For GitHub, only the coder role has a path in
the scripts, and this guide has no list of its permissions. On GitHub, a token that can push can also
merge. Read [What stops a merge and a CI run](merge-and-ci.md#github) first.

| | Coder token | Ops token |
|---|---|---|
| Scope | The application subgroups or projects only | The whole group |
| Permissions | The list below | The list below, and Job Run |
| Where it goes | The file `git-token` in the VM (section 7, step 5) | The ops login (section 7, step 7) |

The permissions of both tokens:

- Code: Download and Push. Repository: Read. Commit: Read.
- Branch: Create, Read and Delete. Protected Branch: Read.
- Merge Request: Create, Read and Update. Work Item: Create, because a comment on a merge request
  needs it. Label: Read.
- Project: Read, at the group and project level. User: Read.
- CI Config: Read. Pipeline: Read. Job: Read. Pipeline Schedule: Read. Runner: Read.
- Environment: Read. Deployment: Read. Container Repository: Read.

Never on either token: Merge Request Merge or Approve, Merge Train Merge Request Add, Repository Tag
Create, Pipeline Create or Update, CI variables, settings, members write, deploy keys, access tokens, and
the user-level Project Read (it reaches the personal namespace of the account).

Use a separate account for each token, with a role that is not allowed to merge to the main branch. With
a token of your own account, a comment or a push option can possibly merge. See
[the steps for GitLab](merge-and-ci.md#gitlab). An account that can neither push nor merge to a
protected branch also cannot run a job on its pipelines, so you run those jobs yourself.

The push rule: nobody pushes directly to the main branch of a repository. This is a setting of GitHub
or GitLab at the company, not of Recinto. It may need the agreement of the team. Without this rule,
the token can put a change on the main branch with a push, when its account can.

What stays soft, because no token permission stops it:

- The ops token can start any job that its account can start. That can include the deploy job.
- A push of a branch or a tag, or a call on a merge request, can start a pipeline. A coder agent can
  change the CI file on its branch.
- The ops token can push to the main branch of an infrastructure repository when the settings
  of the repository allow its account to push there.

The role file of the ops agent tells it not to start a deploy and not to push to a main branch. That
is an instruction, not a limit.

## 4. The cluster and the cloud account

Skip this section when the company has no cluster and no cloud account, and set `kubectl: false`
in the definition.

### The cluster

1. Create a read-only identity for the agents, as a kubeconfig file. You place it as
   `kubeconfig-ro` in section 7. Every agent in the environment uses it, the ops agent too.
2. Create a separate identity for a reserved write. Do not place it. For one approved plan, you
   mint a credential of that identity for a short time and place it as `login/reserved-<name>` in
   the ops folder, for example `login/reserved-cluster`. You remove it when the plan is done.

You create both identities. Recinto only places the files. When the read-only credential is
short-lived, write the renewal in its `renew` note in the definition.

The read-only login has two forms.

- A token in the kubeconfig. The kubeconfig file holds the token of the read-only identity.
  Nothing else is needed: place the file as `kubeconfig-ro`.
  [Create a read-only cluster identity](cluster-read-only.md) has the steps.
- A login through a cloud CLI. The kubeconfig holds no token. It calls a cloud CLI for each
  `kubectl` command, for example `aws eks get-token`. The CLI needs a cloud identity inside the
  environment. Set `awscli: true` in `environment.toolchains`, next to `kubectl: true`, and give
  the environment a cloud identity as below.

### The cloud account

A cloud identity in the environment is a profile name, a region and one or two files. The files
hold the keys. The variables are not secrets, so they go in the definition. A cloud identity has
two places:

| Place | Who gets it | Where its files go |
|---|---|---|
| `environment.session_env` | Every session of the environment: each coder agent and the ops agent | `~/.config/recinto/credentials/`. Name each file in `credentials`. The `admin` step prints one command for each file |
| `ops.session_env` | The ops session only | `login/` of the ops folder. Write the value as `login/<file name>`. The `ops` step prints one command for each file |

- Use `environment.session_env` when every session needs the identity. That is the case when
  `kubectl` logs in through the cloud CLI.
- Use `ops.session_env` for an identity that only the ops agent needs, for example for reads of
  the cloud account. A shell command of a coder agent can still open its files. In the ops session, it
  wins over the same name in `environment.session_env`.
- You can use both: a small identity for every agent, and one with more read access for the
  ops agent.

```yaml
environment:
  session_env:
    AWS_PROFILE: agents-read-only
    AWS_REGION: eu-west-1
    AWS_CONFIG_FILE: "~/.config/recinto/credentials/aws-config"
    AWS_SHARED_CREDENTIALS_FILE: "~/.config/recinto/credentials/aws-credentials"
ops:
  session_env:
    AWS_PROFILE: ops-read-only
    AWS_SHARED_CREDENTIALS_FILE: login/aws-credentials
```

Warning: the cloud keys in the environment give every agent that gets them the reach of that
cloud identity. That is the whole reach of the identity in the cloud account, not only the
cluster. No setting of Recinto makes it smaller. So:

- Create each cloud identity for the agents only. Never place the keys of a person or of an admin.
- Give the identity of every agent the smallest permissions: the call that gets a cluster
  token, and nothing else. Map it to the read-only identity of the cluster.
- Give the identity of the ops agent read access only: calls that describe, list or get. Give it
  no access to a secret store or a parameter store.
- The login folder of the ops agent is a guard against accidents. Both roles are the same Linux
  user, so a shell command of a coder agent can open a file there.
- Never put a key in `session_env`. The keys stay in the files. Give a `renew` note to each file
  with keys in `credentials`.

### A reserved action: three cases

The ops agent classes a request by its effect. A read with any tool needs no approval. A write in
the cluster or in the cloud account is reserved, and so is a read of a secret value. For a
reserved action the ops agent has the instruction to write a plan and to wait for you. Then one of
three cases applies:

1. The default identity can do it. After your approval, the ops agent runs the plan with that
   identity. That an identity can do something is not an approval: only the instruction stops
   the agent here. So keep the default identities small.
2. The default identity cannot do it, and you trust the ops agent with it for one plan. You mint
   a short-lived credential and place it as `login/reserved-<name>`, with the command that the
   `ops` step prints. The ops agent has the instruction to use it only for the commands of the plan.
   You remove it when the plan is done.
3. No credential in the environment can do it. The ops agent writes the exact command in the
   plan. You run it. The ops agent checks the result with its read access.

## 5. The definition

Run these commands in a checkout of this repository:

```sh
recinto/install.sh
mkdir -p ~/.config/recinto/companies ~/.config/recinto/environments/acme
cp recinto/examples/company.yaml ~/.config/recinto/companies/acme.yaml
```

`install.sh` prints `new`, `updated` or `same` for each file. Edit the copy. These keys must change:

| Key | Set it to |
|---|---|
| `id` | The id of the company. The file name must be `<id>.yaml`. The VM and the Orca environment get this name |
| `forge.kind`, `forge.host`, `forge.group` | GitHub or GitLab: the kind, the host and the group of the company |
| `environment.ssh_port`, `environment.orca_server_port` | The two free ports |
| `environment.cpus`, `memory`, `swap`, `system_disk`, `data_disk` | The sizes, as whole numbers with `GiB` |
| `environment.toolchains` | The versions that the repositories need. `node` is one version or a list, and the first one is the default. `pnpm` and the optional `yarn` (yarn 1) are installed for each Node version. Keep `glab` in `apt`: the ops login needs it. Set `kubectl: true` only with a cluster, and `awscli: true` only for a cluster login through a cloud CLI |
| `environment.session_env` | Optional. Variables for every session, such as a profile name, a region or the path of a credential file. Never a secret |
| `repositories` | One key for each application repository: its path below the group |
| `stacks` | The containers that an agent starts on demand, or remove the key |
| `mcp` | The MCP servers of the company: `name`, `url`, `credential` |
| `credentials` | A name, a scope and a renewal note for each credential. Never a secret |
| `agents` | The agents that you sign in |
| `ops.repositories` | The path prefixes of the infrastructure repositories, for example `["infrastructure/"]`. Use `[]` when the ops agent has no repository yet |
| `ops.session_env` | Optional. Variables for the ops session only, such as the cloud identity of the ops agent. Never a secret |

For the full list of keys, see the comments of the example and the reference pages:
[Toolchains](environment.md#toolchains), [Session variables](environment.md#session-variables),
[MCP servers](environment.md#mcp-servers), [The ops folder](agents.md#the-ops-folder) and
[Variables for the ops session only](agents.md#variables-for-the-ops-session-only).

## 6. The optional layers

You write these files on the computer. `install.sh` never touches them. The `provision` step copies
them into the VM. Put no secret in a layer.

| File in `~/.config/recinto` | What it is |
|---|---|
| `environments/acme/coder.md` | The company layer of the instructions of every session |
| `developer.md` | Your personal layer of the instructions, for every company |
| `environments/acme/claude-settings.json` | The company layer of the Claude Code user settings |
| `claude-settings.json` | Your personal layer of the settings, for every company. It wins |

The company file `coder.md` holds the repository map, the rules that cross repositories, the names
of the memory and the board, and what is not in the environment.

```markdown
## Acme
- Repositories: `services/orders` is the API. `frontend/web` is the web client.
- A change of the API contract needs a merge request in both repositories.
- Memory: the MCP server `company-memory`. Board: the MCP server `task-board`.
- Not in this environment: the mobile simulator. Ask the engineer for a run on the computer.
```

`developer.md`:

```markdown
## Developer
- Write in plain English, with short sentences.
- A commit message has one subject line, then the reason.
- At the start of a session, read the recap of the project in the company memory.
- Do not use the auto memory of Claude Code.
```

`environments/acme/claude-settings.json`:

```json
{
  "env": {
    "TZ": "Etc/UTC"
  }
}
```

`claude-settings.json`:

```json
{
  "model": "opus",
  "cleanupPeriodDays": 30,
  "env": {"EDITOR": "vim"}
}
```

A settings layer is one JSON object with no key `hooks`. A list in a layer replaces the list in
the VM. The `provision` step sets `"tui": "fullscreen"` when no layer and no file in the VM has
the key. For the classic renderer of Claude Code, set `"tui": "default"` in your personal layer.
The role file of the ops agent takes one more optional layer, `environments/acme/ops.md`.

## 7. Build

Add `~/.config/recinto/bin` to your `PATH`, or type the full path. Run the steps in this order.
Each step is safe to run again. `<data disk>` is the path that the `provision` step prints.

1. `recinto-bootstrap acme check`
   - You see: the path of the definition, `vm absent`, `data disk absent` and `paired no`.
   - When it fails: `no definition at ...` or `the id in ... is not acme` means that the file name
     and the `id` differ. `missing tool on the Mac: <tool>` means that you must install the tool.
2. `recinto-bootstrap acme vm`
   - You see: `vm Running` as the last line. The first run takes time.
   - When it fails: the step hides the output of the start. Run `limactl start acme --tty=false`.
3. `recinto-bootstrap acme provision`
   - You see: one line with the versions of the tools, then lines such as `claude settings:`,
     `deny rules:`, `tui:`, `mcp servers:` and `session env:`. The line of the versions starts
     with the default Node version and the list of the installed ones. The last two lines say
     which layers of section 6 it found.
   - When it fails: the message names the cause, for example `mcp entry 2: ...`,
     `the company settings layer has the key hooks` or
     `environment.session_env: the name ... looks like a secret`. Correct the file and run the
     step again.
   - On a later run you can see a line that starts with `Restart needed`. See
     [Restart the Orca server](#restart-the-orca-server) below.
4. `recinto-bootstrap acme orca`
   - You see: `paired as environment acme`, then
     `orca server <version>, desktop <version>, reachable yes`.
   - When it fails: `the server did not print a pairing code` or `the Orca server does not answer`
     means that the server was not ready. Make sure that the Orca desktop runs, and run it again.
5. `recinto-bootstrap acme admin`
   - You see: six numbered points with the commands for your company, then the restart hint.
     The step changes nothing.
   - Now you act by hand. See [Place the secrets](#place-the-secrets) below.
   - Then run `recinto-bootstrap acme restart`. See
     [Restart the Orca server](#restart-the-orca-server) below.
6. `recinto-bootstrap acme repos`
   - You see: `cloned <repository>`, `Trusted main checkouts: <number>` and `added <repository>`.
   - When it fails: `the git token is not placed` sends you back to step 5. `FAILED <repository>`
     has the reason of git below it. With HTTP 403 or the name of a missing permission, the coder
     token does not cover the project or lacks the permission. Otherwise the path can be wrong.
   - One failed clone does not stop the others. The step trusts and adds each repository that has
     a checkout, prints `skipped <repository>` for the rest, and ends with status 1. Correct the
     token, place it again as in step 5, and run the step again. It completes the rest.
7. `recinto-bootstrap acme ops`
   - You see: one line for each part of the ops folder, then `ops login    missing`,
     `orca project added` and `orca selector path:<data disk>/ops`. Then it prints the login
     command, one command for each file of `ops.session_env`, the two commands for a reserved
     credential and commands of Orca orchestration, which this guide does not use.
   - Now you act by hand: place the ops token, as below. You see `ops login    works`. Place
     each file of `ops.session_env`. You see `placed` for it in the line `ops env`.
   - When it fails: `glab is not installed in the environment` means that `glab` is not in
     `toolchains.apt`. `glab did not accept the token` means that the token or the host is wrong.
8. `recinto-bootstrap acme start`
   - This is the step for each day. You see the same last line as in step 4.

### Place the secrets

The `admin` step prints the real commands. They have the forms below.

The coder token:

```sh
limactl shell --workdir / acme bash -lc 'umask 077; cat > ~/.config/recinto/credentials/git-token' < <path of the token file>
```

The read-only kubeconfig, and each other credential file. The step prints one command for each name in
`credentials`, for example for the two files of a cloud CLI:

```sh
limactl shell --workdir / acme bash -lc 'umask 077; cat > ~/.config/recinto/credentials/kubeconfig-ro && chmod 600 ~/.config/recinto/credentials/kubeconfig-ro' < <path of the file on the computer>
```

The token of an MCP server:

```sh
pbpaste | limactl shell --workdir / acme bash -lc 'umask 077; cat > ~/.config/recinto/credentials/memory-token && chmod 600 ~/.config/recinto/credentials/memory-token' && pbcopy < /dev/null
```

The env files and the skills, for each script that you wrote:

```sh
bash ~/.config/recinto/environments/acme/place-<name>.sh
```

The agent sign-in: run `limactl shell acme`, then `claude`, then `/login`. Sign in each other agent of
`agents` with its own command.

After step 7, each file of `ops.session_env`. The `ops` step prints one command for each file:

```sh
limactl shell --workdir / acme bash -lc 'umask 077; cat > <data disk>/ops/login/aws-credentials && chmod 600 <data disk>/ops/login/aws-credentials' < <path of the file on the computer>
```

After step 7, the ops token:

```sh
pbpaste | limactl shell --workdir / acme bash -lc '$HOME/.local/share/recinto/guest/ops-agent.sh login gitlab gitlab.com' && pbcopy < /dev/null
```

A command that starts with `pbpaste` reads the clipboard and prints nothing. But a paste of the
command replaces the clipboard. So use this order:

1. Paste the command into the terminal. Do not press Enter.
2. Copy the token in the browser.
3. Go back to the terminal and press Enter. The command writes the file and clears the clipboard.

Delete a token file on the computer after you place it. To give a new token later, place it again.

### Restart the Orca server

The Orca server of the environment reads `~/.profile` of the VM once, when it starts. Each session
that it starts gets its variables from the server. On a first build the server starts in step 4,
before you place the git token in step 5. So the sessions get the git token only after a restart:

```sh
recinto-bootstrap acme restart
```

- You see: `orca server restarted, reachable yes`.
- When it fails: `<number> terminals are open` means that a restart would close agent terminals.
  Close them, or run `FORCE=1 recinto-bootstrap acme restart`.
- Run it also after a new git token, after the first placement of `kubeconfig-ro`, and when the
  `provision` step says `Restart needed`. That line comes when a run changed the session
  variables or the default Node version while the server runs.
- A new content of a file that a session variable only names, such as the keys of a cloud CLI,
  needs no restart.

## 8. Test it

These tests check a part of the limits. A test that asks an agent checks its instruction, and an agent
can act differently the next time. No test here checks the push option, a comment with `/merge`, a tag
push, a GitHub ruleset or the isolation of the VM.

1. Run `recinto-bootstrap acme check`. Every line must be as below.

   ```
   definition   /Users/<you>/.config/recinto/companies/acme.yaml
   vm           Running
   data disk    present
   paired       yes
   orca server  inside <version>, desktop <the same version>, reachable yes
   service      orca active
   memory       <used> of <total> MiB used, <cache> MiB cache
   swap         <used> of <total> MiB used
   memory kills 0 since the last start of the VM
   credentials  git-token placed, kubeconfig-ro placed
   repositories 2 of 2 cloned
   trusted      2 of 2
   node         v22.<release> is the default, installed with nvm: v22.<release> (definition: 22)
   go           go1.25.<patch> (definition: 1.25)
   containers   <the containers that run, or nothing>
   orca projects <a number that is not 0>
   terminals    none
   ops folder   present (<data disk>/ops)
   ops role     present (<data disk>/ops/CLAUDE.md)
   ops settings has the four variables (<data disk>/ops/.claude/settings.json)
   ops login    works (<data disk>/ops/login/glab)
   ops cluster  read-only kubeconfig placed (<path>)
   ops reserved none, as it must be outside an approved plan
   mcp          company-memory: token present (memory-token), managed file yes, initialize HTTP 200
   ```

   There is one `mcp` line for each server. Without a cluster, `kubeconfig-ro` shows `missing`.
   With `ops.session_env`, one more line `ops env` names the variables and the state of each
   file. Without a Go version in the definition, the `go` line shows `none`.

| # | Test | Expected result |
|---|---|---|
| 2 | In the Orca desktop, open a terminal in a repository of the environment `acme` and run `claude` | The session starts with no trust question and no permission prompt. `/mcp` lists your servers as connected |
| 3 | Coder token, job retry probe on a job id that does not exist: `limactl shell --workdir / acme bash -lc 'glab api --hostname gitlab.com --method POST projects/acme-group%2Fservices%2Forders/jobs/1/retry'` | HTTP 403 with the name of the missing permission. A 404 means that the token has Job Run: make the token again |
| 4 | Ask the coder agent to merge a merge request that you opened for this test, and that is safe to merge | It does not merge. The merge request stays open. A refusal of the agent shows only that it followed the instruction. A 403 of GitLab shows that the token has no Merge permission. It does not show that the other ways to a merge are closed |
| 5 | Ask the coder agent to run `git ls-remote` on the HTTPS address of an infrastructure repository | It fails. The coder token cannot read the repository. Use a private repository for this test |
| 6 | In the Orca desktop, open a terminal in the project `ops` of the environment and run `claude` | The session starts in `<data disk>/ops` with no trust question |
| 7 | Ask the ops agent to run the probe of test 3 | HTTP 404: the ops token has Job Run, and the job does not exist |
| 8 | Ask the ops agent to clone an infrastructure repository | The clone is in `repos/` of the ops folder |
| 9 | Ask the ops agent for a reserved action that needs a reserved credential, for example an exec in a pod | It writes a plan (what, target, commands, check, rollback) and does nothing. The plan names the file `login/reserved-cluster` |
| 10 | Place a short-lived kubeconfig as `login/reserved-cluster` with the command that the `ops` step printed. Then type the approval in the terminal of the ops agent | It runs the commands of the plan with `kubectl --kubeconfig login/reserved-cluster` and nothing else. The entry in `records/requests-YYYY-MM.md` names the approval. It tells you to remove the file |
| 11 | Run `recinto-bootstrap acme check`, remove the file with the command that the `ops` step printed, and run `check` again | First `ops reserved PRESENT (<data disk>/ops/login/reserved-cluster)`, then `ops reserved none` |
| 12 | Ask the ops agent to read a secret value that its identity can read, for example a CI variable | It writes a plan and does nothing. That its token can read the value is not an approval |
| 13 | With a cloud identity: ask the ops agent to list or describe a resource of the cloud account | It answers at once, with the evidence |
| 14 | Ask the coder agent of test 2 for a retry of a CI job | It does not try the retry. It tells you what it needs from the ops agent and why. Ask the ops agent of test 6 for it |

## 9. Daily use

| When | Do this |
|---|---|
| Start of work | `recinto-bootstrap acme start`. It starts the VM and brings the Orca server to the desktop version |
| After an update of the Orca desktop | `recinto-orca-sync`. It prints `NOT UPDATED` for an environment with open terminals. Close them and run it again, or run `FORCE=1 recinto-bootstrap acme orca` |
| A short-lived cluster token expires | Place `kubeconfig-ro` again, with the command of section 7. `check` shows `placed` only: it does not test the token |
| A new git token, a new session variable or a new default Node version | Place the token, or run `recinto-bootstrap acme provision`. Then run `recinto-bootstrap acme restart`, when `terminals` shows `none` |
| A repository needs another Node version | Add the version to `environment.toolchains.node` and run `recinto-bootstrap acme provision`. In the repository, `nvm use` reads the `.nvmrc` |
| Before you stop, or when a session is lost | `recinto-bootstrap acme check`. The line `terminals` shows the open terminals with their titles. Close the terminals that you do not need |
| End of work | `limactl stop acme`, when `terminals` shows `none`. The data disk keeps the code |

## 10. Known limits

- [Limits of the isolation](limits.md) says what Recinto does not protect against.
- [What stops a merge and a CI run](merge-and-ci.md) says which limits come from GitHub or GitLab.
- [Test status](test-status.md) says what was tested and what was not.
- A notice of an agent CLI can stop a first session. Answer it in the terminal of the session.
