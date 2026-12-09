<h1 align="center">gitlab-mirror</h1>

<p align="center">Keeps a copy of every Gitguy268 repo on GitLab.com, synced every hour.</p>

<p align="center">
  <a href="#how-it-works">How it works</a> ·
  <a href="#set-up">Set up</a> ·
  <a href="#run-it-by-hand">Run it by hand</a> ·
  <a href="#limits">Limits</a>
</p>

<p align="center">
  <a href="https://github.com/Gitguy268/gitlab-mirror/actions/workflows/mirror.yml"><img alt="mirror" src="https://github.com/Gitguy268/gitlab-mirror/actions/workflows/mirror.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="MIT" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

GitHub stays the main home. GitLab.com's own pull mirroring is a paid feature, so this repo pushes from the GitHub side instead.

## How it works

A scheduled GitHub Action runs [`mirror.sh`](mirror.sh) at 17 minutes past every hour. For each repo the owner has on GitHub it:

1. creates `gitlab.com/<you>/<repo>` if it is missing, with the same visibility (public or private), CI, issues, merge requests and wiki turned off, and the description `Mirror of https://github.com/Gitguy268/<repo>`
2. compares branches and tags on both sides with `git ls-remote` and skips the repo when they already match
3. otherwise fetches branches and tags from GitHub and force-pushes them to GitLab, removing branches and tags that are gone on GitHub, and sets the same default branch

New GitHub repos are picked up on the next run. A GitLab project with the same name that this mirror did not create is left alone and reported as a failure.

## Set up

You need two tokens, stored as Actions secrets in this repo.

| Secret | Where to make it | Access |
| --- | --- | --- |
| `GITLAB_TOKEN` | [GitLab personal access tokens](https://gitlab.com/-/user_settings/personal_access_tokens) | scope `api` |
| `GH_READ_TOKEN` | [GitHub fine-grained tokens](https://github.com/settings/personal-access-tokens/new) | all repositories, Contents: read, Metadata: read |

GitLab tokens expire after at most a year, so the run starts failing on that date until you make a new one.

```sh
gh secret set GITLAB_TOKEN  -R Gitguy268/gitlab-mirror
gh secret set GH_READ_TOKEN -R Gitguy268/gitlab-mirror
```

Each command asks for the value without showing it.

## Run it by hand

From the Actions tab, or:

```sh
gh workflow run mirror.yml -R Gitguy268/gitlab-mirror                  # every repo
gh workflow run mirror.yml -R Gitguy268/gitlab-mirror -f only="needle"  # just one
```

Locally, with the same two tokens in the environment:

```sh
GITLAB_TOKEN=... GH_TOKEN=... ./mirror.sh
```

## Limits

Only git history is copied: branches and tags. GitHub Releases and their files, issues, pull requests, Pages, Actions and Git LFS objects are not. None of the repos use LFS today.

GitHub turns off scheduled workflows after 60 days without a commit. The workflow re-enables itself after every scheduled run to avoid that.
