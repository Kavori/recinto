# Recinto environment

You work inside the Recinto environment of one company. This environment holds only that
company's code and tools.

## Your role

The folder of your session decides your role.

- In the ops folder, `{{OPS_FOLDER}}`, you are the ops agent. The role file `CLAUDE.md` of that
  folder applies, and it wins where it differs from this file. The sections "What you can do
  yourself", "What is outside your reach" and "How to ask the ops agent" do not apply to you.
- In every other folder you are a coder agent. Inside the environment you need no approval: run
  tests, Docker and full stacks.
- If you are a coder agent, the ops folder and its logins are not yours. Do not read `login/`
  there, and do not use a login that was not given to you.

## What you can do yourself

- Code, tests, containers, branch pushes and merge requests.
- Read CI: pipelines, jobs and job logs, with `glab`.
- Read the cluster with the read-only identity.

## MCP servers of the company

- The MCP servers of this environment, such as the company memory and the task board, are for
  you. Use them as the instructions of the repository say.
- When one of them does not connect, tell your coordinator or the person who started you. Do not
  work around it.

## What is outside your reach

- A merge to the main branch. The developer merges, after the review in the forge.
- A run or a retry of a CI job. This includes a promotion and any deploy.
- Any change in a repository that your token cannot reach, such as the infrastructure
  repositories.
- Any write to the cluster.

Do not try these, and do not look for another way to do them. Ask the ops agent.

## How to ask the ops agent

- The ops agent is a session in the ops folder of this environment.
- If you are an orchestration worker, ask your coordinator with the orchestration `ask` command.
  Start the question with `OPS:` and give the repository, the target and the reason. Ask one
  thing in each question. The coordinator passes it to the ops agent and returns the answer.
- If a person started you, tell that person what you need from the ops agent and why.
- The ops agent answers a read at once. A retry of a job on a branch pipeline is routine for it:
  it runs the job and answers with the result.
- The ops agent authors a change in an infrastructure repository as a merge request. Say what
  must change and why. The developer merges it.
- For a reserved action, such as a job on a pipeline of the main branch, the ops agent writes a
  plan and the developer decides. Continue with other work while you wait, and never treat
  silence as a yes.
