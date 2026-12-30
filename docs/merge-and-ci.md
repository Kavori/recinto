# What stops a merge and a CI run

Recinto has two rules: an engineer merges, and a coder agent does not run CI jobs. Recinto does not
enforce these rules. It places the token that you create and gives the agents their instructions.
The permissions of the token and the settings of GitHub or GitLab are the hard limits.

The facts on this page come from the documentation of GitHub and GitLab, read on 2026-12-30. See
[Sources](#sources). Where the documentation is silent, this page assumes the unsafe case.

The [tests of the setup guide](setup-a-company.md#8-test-it) check a part of these limits. They do not
check the push option, a comment, a tag push or a GitHub ruleset. Nobody has tested those with Recinto.

## Who enforces what

| Rule | Recinto | GitHub or GitLab |
|---|---|---|
| An agent does not merge | Instruction only | GitLab: nobody can push to the main branch, the token has no Merge permission, and its account is not in **Allowed to merge**. GitHub: a ruleset stops a merge without an approval, but the agent can approve a pull request of another account. After an approval, the token can merge. A second ruleset can restrict updates, but the documentation does not say that this stops a merge through the API |
| An agent does not push to the main branch | Instruction only | GitLab: the account of the token is not in **Allowed to push and merge**. GitHub: an active ruleset requires a pull request, and the account is not in its bypass list |
| A coder agent does not run or retry a job | Instruction only | The permissions of the token stop the calls that run or retry a job. They do not stop a new pipeline |
| A push, or a call on a merge request, starts no pipeline | No rule | The CI configuration of the repository decides |
| The ops agent does not start a deploy | Instruction only | A protected branch, when the account of the token can neither push to it nor merge into it [6], and the deploy credentials are protected. The same for a protected tag, when that account cannot create it [12] |

Each limit holds for one token. Both roles are the same Linux user in the VM, so a coder agent can open
the ops token and use it. Only an instruction stops that. So set the limits of the ops token as if each
agent had it.

## GitLab

### Merge

A fine-grained token has a separate Merge permission for merge requests [1]. Without it, the token
cannot call the merge endpoint. This is not enough, because the token needs `Code: Push` for its
work, and there are at least three other ways to a merge:

- **A direct push.** A user who is allowed to push to the main branch needs no merge request [3].
  The token acts with your access [2], so it can do this when you can.
- **A push option.** `git push -o merge_request.auto_merge` asks GitLab to merge when the checks
  pass [4]. The documentation does not say which permission of a fine-grained token this needs.
  Assume that a token with `Code: Push` can do it, until a test in your project shows otherwise.
- **A comment.** The quick action `/merge` in a comment on a merge request merges it, or sets it to
  merge later [17]. GitLab runs the quick actions of a comment that comes through the API [18]. The
  coder token can write comments with `Work Item: Create`, and also with `Merge Request: Create` or
  `Merge Request: Update` [1]. The documentation does not say whether GitLab also checks the Merge
  permission. Assume that this works. Assume the same for the quick action `/approve`.

A merge train has a permission of its own, `Merge Train Merge Request: Add` [1]. Do not give it to a
token of an agent.

The ops token has the same permissions for code and merge requests, so all this applies to it too.

Do these steps in each project:

1. Protect the main branch.
2. Set **Allowed to push and merge** to **No one**. A new rule selects Maintainers [3].
3. To close the push option and the comment too, use a separate account for the token. Give that
   account a role that **Allowed to merge** does not include.

With a token of your own account, step 3 is not possible when you merge yourself. Then only the
instruction stops the push option and the comment.

A project access token has a role and a bot user [5]. When you use one in place of a fine-grained
token, its role and scopes decide, so step 3 applies to it.

### CI

- The permission `Job: Run` starts or retries a job. `Pipeline: Create` starts a pipeline, and
  `Pipeline: Update` retries one [1]. Do not give them to the coder token.
- A push of a branch or a tag, or a new merge request, can start a pipeline with no such permission
  [6].
- `Merge Request: Update`, which the coder token has, can also start a merge request pipeline [1]. The
  same permission rebases a merge request, and a rebase creates a pipeline unless the call says no
  [19]. The quick action `/run_pipeline` in a comment is one more way [17].
- The agent can change `.gitlab-ci.yml` on its branch, so it can choose what that pipeline does.

Protect what a pipeline can reach:

1. Mark each deploy variable as protected. Only pipelines of protected branches and protected tags get
   those variables [13]. A merge request pipeline can get them too, when a project setting allows it
   and both branches are protected [14].
2. Run the deploy job on a protected runner. A runner that is marked as protected runs jobs only for
   protected branches, or for protected tags [6][20]. A rule in `.gitlab-ci.yml` that names a branch is
   not a limit, because the agent can change that file on its own branch.
3. When a tag starts your deploy, protect the pattern of the tag name. In **Allowed to create**, do
   not select a role or a group that includes the account of the token [12]. The token acts with the
   access of its account [2], so this needs a separate account for the token when you create the tags
   yourself.
4. When a job logs in to a cloud with an ID token of GitLab, let the cloud check the project and the
   protected branch or tag [21]. The protected variables do not help there.

The permission `Repository Tag: Create` is for the API [1]. Do not give it to the coder token. For
a Git push, the documentation names only `Code: Push` and does not mention tags [2]. Assume that a
token with `Code: Push` can also push a tag, and that the tag starts a pipeline. This has not been
tested with Recinto.

## GitHub

### Merge

A fine-grained token has no separate merge permission. `Contents: write` allows a push, and the same
permission allows the merge of a pull request [7][8]. So each token that can push can also merge,
unless a rule on the branch stops it.

Rulesets work in public repositories on each plan. In private repositories, they need GitHub Pro, Team
or Enterprise Cloud [15].

To stop a merge of the agent's own pull request without your approval, do these steps in each
repository:

1. Create a ruleset. Set the enforcement status to **Active**, because a new ruleset starts as
   **Disabled**, and add the main branch as the target. Require a pull request with at least one
   approval [9].
2. Create the coder token in a separate account with write access, not in your own account. The
   author of a pull request cannot approve it [10], so the agent cannot approve its own work. This
   needs an organization that has the separate account as a member. A fine-grained token does not work
   for an outside collaborator, or for a collaborator of a personal repository [22].
3. Keep that account out of the bypass list of the ruleset. An account in the list can merge without
   the approval [9].
4. In the same rule, select **Dismiss stale pull request approvals when new commits are pushed** [9].
   Without it, the agent can change the code after your approval, and the approval stays.
5. In the same rule, select **Require approval of the most recent reviewable push** [9]. The token needs
   `Pull requests: write` to open a pull request, and the same permission approves one [7]. Without this
   rule, the agent can push to a pull request that another account opened, and then approve it.

These steps leave two ways open:

- The agent can approve a pull request that another account opened, when the agent did not push last.
  That includes your own pull requests.
- After an approval, the token can merge the pull request.

To keep the merge for you, add a second ruleset:

1. Set the enforcement status to **Active**, and add the main branch as the target.
2. Select **Restrict updates**. Only accounts that can bypass the ruleset can then push to the branch
   [9].
3. In the bypass list, add a role or a team that includes you and not the account of the token [9], for
   example the repository admin role. Do not add the write role, because the account of the token has
   it. The REST API also accepts one user [16].

Use a second ruleset, because a bypass applies to all rules of its ruleset. The rules of all rulesets
of a branch apply together [15], so your own merge still needs the approval of the first one.

The page about the rules describes **Restrict updates** for a push [9]. It does not say what happens to
a merge through the API. Assume that the token can still merge, until a test in your repository shows
otherwise: let the account of the token try to merge an approved pull request that is safe to merge.
None of these GitHub steps has been tested with Recinto.

With a token of your own account, the pull requests are yours. You cannot approve them, and a bypass
for you is also a bypass for the agent.

### CI

- `Actions: write` starts or reruns a workflow [7]. Do not give it to the coder token.
- A push of a branch or a tag can start a workflow, also a workflow that is not on the default branch
  [11].
- `Contents: write` can also send a `repository_dispatch` event [7]. It starts each workflow that
  listens for that event.
- GitHub has a separate `Workflows` permission for changes of workflow files [7]. Do not give it to
  the coder token, unless its work needs it.

Protect the deploy secrets, because a workflow that the agent starts can possibly read a secret of the
repository. Put them in an environment. A job gets the secrets of an environment only after the
protection rules of the environment pass [23]:

- Add yourself as a required reviewer, and not the account of the token. On the plans Free, Pro and Team, this works in public
  repositories only [23].
- Restrict the environment to selected branches and tags. Do not use the option **Protected branches
  only** with a ruleset: it looks at branch protection rules, and without one, all branches can deploy
  [23].

This has not been tested with Recinto.

## The state of GitHub support

The scripts accept `forge.kind: github` for the coder role: the git credential, the `GH_TOKEN`
variable and the clones. The `ops` step stops for GitHub. This repository has no list of token
permissions for GitHub and no record of a run with it.

## Sources

All pages were read on 2026-12-30.

| # | Page |
|---|---|
| 1 | GitLab, [Fine-grained permissions for REST API](https://docs.gitlab.com/auth/tokens/fine_grained_access_tokens_rest/) |
| 2 | GitLab, [Fine-grained personal access tokens](https://docs.gitlab.com/auth/tokens/fine_grained_access_tokens/) and [Git and other operations](https://docs.gitlab.com/auth/tokens/fine_grained_access_tokens_other/) |
| 3 | GitLab, [Protected branches](https://docs.gitlab.com/user/project/repository/branches/protected/) |
| 4 | GitLab, [Push options](https://docs.gitlab.com/topics/git/commit/) |
| 5 | GitLab, [Project access tokens](https://docs.gitlab.com/user/project/settings/project_access_tokens/) and [Roles and permissions](https://docs.gitlab.com/user/permissions/) |
| 6 | GitLab, [CI/CD pipelines](https://docs.gitlab.com/ci/pipelines/) |
| 7 | GitHub, [Permissions required for fine-grained personal access tokens](https://docs.github.com/en/rest/authentication/permissions-required-for-fine-grained-personal-access-tokens) |
| 8 | GitHub, [REST API: Merge a pull request](https://docs.github.com/en/rest/pulls/pulls#merge-a-pull-request) |
| 9 | GitHub, [Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets) and [Creating rulesets for a repository](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository) |
| 10 | GitHub, [Approving a pull request with required reviews](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/reviewing-changes-in-pull-requests/approving-a-pull-request-with-required-reviews) |
| 11 | GitHub, [Events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#push) |
| 12 | GitLab, [Protected tags](https://docs.gitlab.com/user/project/protected_tags/) |
| 13 | GitLab, [CI/CD variables](https://docs.gitlab.com/ci/variables/) |
| 14 | GitLab, [Merge request pipelines](https://docs.gitlab.com/ci/pipelines/merge_request_pipelines/) |
| 15 | GitHub, [About rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets) |
| 16 | GitHub, [REST API: Rules](https://docs.github.com/en/rest/repos/rules) |
| 17 | GitLab, [Quick actions](https://docs.gitlab.com/user/project/quick_actions/) |
| 18 | GitLab, [Notes API](https://docs.gitlab.com/api/notes/) |
| 19 | GitLab, [Merge requests API](https://docs.gitlab.com/api/merge_requests/) |
| 20 | GitLab, [Configuring runners](https://docs.gitlab.com/ci/runners/configure_runners/) |
| 21 | GitLab, [Connect to cloud services](https://docs.gitlab.com/ci/cloud_services/) |
| 22 | GitHub, [Managing your personal access tokens](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens) |
| 23 | GitHub, [Deployments and environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments) |
