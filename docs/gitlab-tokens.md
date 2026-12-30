# Create and check the GitLab tokens

Follow this guide to create the coder token and the ops token on GitLab, and to check what the coder
token can read. The example group is `acme-group`. Section 3 of the
[setup guide](setup-a-company.md#3-github-or-gitlab) has the list of permissions for both tokens.

## Before you start

Protect the main branch of each project. The token alone does not stop a merge. See
[What stops a merge and a CI run](merge-and-ci.md#gitlab).

Use a separate account for each token, with a role that is not allowed to merge to the main branch. With
your own account, only the instruction stops some of the ways to a merge.

## Create a token

1. Sign in with the account of the token. In GitLab, select your avatar, and then select **Edit profile**.
2. Select **Access > Personal access tokens**.
3. Select **Generate token > Fine-grained token**.
4. Enter a name that says the role and the company, for example `acme-coder`.
5. Enter an expiration date. A short life limits the damage of a leak.
6. Under **Group and project access**, select the groups or projects of the role.
7. On the **Group and project** tab, add the permissions of the setup guide.
8. On the **User** tab, add `User: Read` only.
9. Select **Generate token**. GitLab shows the token one time only.
10. Place the token in the VM. See [Place the secrets](setup-a-company.md#place-the-secrets).

Do the steps again for the ops token, with the whole group and the permission `Job: Run`.

Give `Project: Read` on the **Group and project** tab, not on the **User** tab. The user permission
reaches your personal namespace and not the group.

## Check the coder token

The commands below only read. Replace the project path, and write each `/` in it as `%2F`.

```sh
limactl shell acme
P=projects/acme-group%2Fservices%2Forders
for path in "$P" "$P/repository/tree" "$P/repository/commits" "$P/repository/branches" \
  "$P/merge_requests" "$P/pipelines" "$P/jobs" "$P/environments" "$P/deployments"; do
  if glab api --hostname gitlab.com "$path" >/dev/null 2>&1; then echo "ok     $path"; else echo "FAILED $path"; fi
done
```

Each line must start with `ok`. For a line with `FAILED`, run the `glab api` command of that path
again without the redirections, and read the error:

| Error | Meaning |
|---|---|
| 403 with `insufficient_granular_scope` | The token has no permission for this call. The message names the permission, for example `[Environment: Read]` |
| 404 | The path is wrong, or the token or your account cannot see the project |

On a public project, GitLab can answer a call that the token does not cover. Use a private project
for this check.

To check that the token cannot retry a job, use test 3 of
[Test it](setup-a-company.md#8-test-it). The test does not show that the token cannot start a pipeline. See
[What stops a merge and a CI run](merge-and-ci.md#ci).
