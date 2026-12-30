# Recinto: instructions for agents

## This repository is public

Everything here is public: files, commit messages, branch names and pull requests. Do not write the name of a client, a company or a person, a private host name or address, a path of a personal machine, or a working note for the owner. Use invented names, for example Acme. When you are not sure, ask before you push.

## Layout

- `recinto/` holds the tool. Its [README](recinto/README.md) says what each file does.
- `docs/` holds the guide and the reference pages. Its [README](docs/README.md) lists them.
- `docs/diagrams/` holds the sources and the exports of the diagrams.

## Rules

- Do not run `recinto-bootstrap` to test a change. It creates and changes virtual machines.
- When you change a script, change the page that describes it in the same pull request.
- State only what the repository shows. When something ran, add it to
  [Test status](docs/test-status.md). When it did not run, say so there.
- Write short sentences in plain English.

## Checks

This repository has no automated tests. Before you commit, check the syntax of each script:

```sh
for f in recinto/install.sh recinto/bin/* recinto/guest/*.sh; do bash -n "$f" || echo "FAILED $f"; done
```
