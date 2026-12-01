# GitLab fine-grained tokens

How to mint a per-company GitLab personal access token that can actually see the
company's group, then install and check it. One token per company, 90-day expiry,
named `agent-<company>-<machine>`.

## Why group permissions matter

Fine-grained tokens have two permission areas. **User permissions** apply to your
personal namespace. **Group and project permissions** apply only to the groups and
projects you add there.

If you grant Project: Read only under User permissions, the token can see personal
projects but not the company group. `GET /api/v4/projects/<id>` on a group project
returns 403 with `requires Project: Read`, and a listing of the group shows only a
couple of projects (or none) instead of the full group.

Scope the company group under Group and project permissions, and grant Project: Read
there.

## Create the token

In GitLab, open Preferences → Access tokens and create a fine-grained personal
access token (group access tokens need a paid plan, which is why this template
uses a fine-grained PAT).

1. Name it `agent-<company>-<machine>` and set a 90-day expiry.
2. Under **Group and project permissions**, add the company group and grant:

   * Project: Read
   * Repository: Read
   * Code: Download and Push
   * Commit: Read
   * Branch: Create, Read, Delete
   * Merge Request: Create, Read, Update (no Merge, no Approve). Sessions never merge:
     `glab mr merge` is denied for every session (see [git-in-sessions.md](git-in-sessions.md)).
   * Pipeline: Read (Create optional, if agents should start pipelines)
   * Job: Read and Run (Run is what `glab ci trigger` needs to play a manual job; the
     ci-guard hook asks first unless the repository is in the company's `ci_jobs.no_prompt_repos`)
   * Environment: Read
   * Deployment: Read
   * Work Item: Create, Read

   Repository, Commit, Environment and Deployment Read are easy to miss. Without them,
   `glab`/API calls for compare, repository tree, commits, environments and deployments fail
   with `insufficient_granular_scope`, even though clone and push work.

3. Optionally, under **User permissions**, add Personal Access Token: Read (so the
   token can self-check) and User: Read.

If fine-grained tokens are not available on that GitLab host, use a classic PAT
with `read_api`, `read_repository` and `write_repository`. That is broader than
the fine-grained set above.

## Install

Save the token to `~/.company-env/<company>/gitlab-token` and lock down the file.
`<company>` is the company `id` in your config, and `gitlab-token` must match that
company's git `token_file` (the example config uses this name).

```sh
umask 077
mkdir -p ~/.company-env/<company>
chmod 700 ~/.company-env ~/.company-env/<company>
# paste the token into the file, no trailing spaces, then:
chmod 600 ~/.company-env/<company>/gitlab-token
```

Do not print the token. The generated direnv `.envrc` block in each of that
company's folders loads this file as `GITLAB_TOKEN` when it exists:

```sh
[ -f "$E/gitlab-token" ] && export GITLAB_TOKEN="$(cat "$E/gitlab-token")"
```

(`$E` is `~/.company-env/<company>`.) Open a new terminal, or run `direnv reload`
in a company folder, after you add or replace the file. `./install.sh status`
reports whether the file is present; it never reads the value.

## Verify (read-only)

This snippet only issues GET requests. It reads the token from the file, puts the
header in a variable, and prints HTTP status codes and a project count. It never
prints the token. Do not run it under `sh -x` / `set -x`.

Set `GROUP` to the company group (path or numeric id) and `PROJECT_ID` to one
project in that group (path or numeric id). Set `COMPANY` or `TOKEN_FILE`.
`GITLAB_HOST` defaults to `gitlab.com`.

```sh
#!/bin/sh
# Read-only check that a company GitLab token can see the scoped group.
# Prints HTTP status codes and a project count. Never prints the token.
set +x

GITLAB_HOST="${GITLAB_HOST:-gitlab.com}"
: "${GROUP:?set GROUP to the company group path or numeric id}"
: "${PROJECT_ID:?set PROJECT_ID to a project in that group (path or numeric id)}"
if [ -z "${TOKEN_FILE:-}" ]; then
  : "${COMPANY:?set COMPANY (for ~/.company-env/<company>/gitlab-token) or TOKEN_FILE}"
  TOKEN_FILE="$HOME/.company-env/$COMPANY/gitlab-token"
fi

if [ ! -r "$TOKEN_FILE" ]; then
  printf 'missing or unreadable: %s\n' "$TOKEN_FILE" >&2
  exit 1
fi

# Encode slashes so group/project paths work as API ids.
enc() {
  printf '%s' "$1" | sed 's|/|%2F|g'
}

token=$(tr -d '\n\r' < "$TOKEN_FILE")
auth_header="PRIVATE-TOKEN: ${token}"
base="https://${GITLAB_HOST}/api/v4"
pid=$(enc "$PROJECT_ID")
gid=$(enc "$GROUP")

http_code() {
  curl -sS -o /dev/null -w '%{http_code}' --header "$auth_header" "$1"
}

printf 'GET /projects/%s: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid")"
printf 'GET /projects/%s/repository/branches: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid/repository/branches")"
printf 'GET /projects/%s/merge_requests: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid/merge_requests")"
printf 'GET /projects/%s/jobs: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid/jobs")"
printf 'GET /projects/%s/pipelines: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid/pipelines")"
printf 'GET /projects/%s/repository/tree: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid/repository/tree")"
printf 'GET /projects/%s/repository/commits: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid/repository/commits?per_page=1")"
printf 'GET /projects/%s/environments: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid/environments")"
printf 'GET /projects/%s/deployments: %s (expect 200)\n' "$PROJECT_ID" "$(http_code "$base/projects/$pid/deployments?per_page=1")"

# Count group projects. Prefer the X-Total header; otherwise page with per_page=100.
page=1
counted=0
xtotal=
gstatus=
while :; do
  hdr=$(mktemp) || exit 1
  body=$(mktemp) || exit 1
  gstatus=$(curl -sS -D "$hdr" -o "$body" -w '%{http_code}' --header "$auth_header" \
    "$base/groups/$gid/projects?include_subgroups=true&per_page=100&page=$page")
  if [ -z "$xtotal" ]; then
    xtotal=$(awk 'tolower($1)=="x-total:" {print $2; exit}' "$hdr" | tr -d '\r')
  fi
  n=$(python3 -c 'import json,sys
p=sys.argv[1]
try:
    data=json.load(open(p))
except Exception:
    data=None
print(len(data) if isinstance(data, list) else 0)' "$body")
  counted=$((counted + n))
  next=$(awk 'tolower($1)=="x-next-page:" {print $2; exit}' "$hdr" | tr -d '\r')
  rm -f "$hdr" "$body"
  if [ "$gstatus" != "200" ]; then
    break
  fi
  if [ -n "$xtotal" ] || [ -z "$next" ]; then
    break
  fi
  page=$next
done

if [ -n "$xtotal" ]; then
  gcount=$xtotal
else
  gcount=$counted
fi
printf 'GET /groups/%s/projects (include_subgroups, per_page=100): %s (expect 200), count=%s\n' \
  "$GROUP" "$gstatus" "$gcount"

unset token auth_header
```

Copy the script into a file and run it (paths below are examples, not a real group):

```sh
GITLAB_HOST=gitlab.com \
GROUP=example-group \
PROJECT_ID=example-group/example-app \
COMPANY=globex \
  sh ./verify-gitlab-token.sh
```

All nine project endpoints and the group listing should return 200. A 403 with
`insufficient_granular_scope` on tree, commits, environments or deployments means the
matching Read permission above is missing. The count is
how many projects the token can see in the group, including subgroups. A 403 on
`GET /projects/:id` with `requires Project: Read`, or a group count of only a
couple of projects when the group has many, usually means Project: Read was
granted only under User permissions.
