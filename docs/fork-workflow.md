# Fork workflow: fullsend in a fork you contribute upstream

Verified against fullsend v0.58.0 source (`reusable-dispatch.yml`, agents
post-scripts). This file replaces an earlier design that assumed config keys
which do not exist (`agents:` as a map, `allowed_target_branches`,
`CODE_ALLOWED_TARGET_BRANCHES` globs, `github setup --branch`). None of those
are real.

## The topology that works: one plane

```
origin/<default> = upstream/main + .fullsend/ + shim workflows   (integration branch)
   ├── agent/125-fix-foo   ──►  PR into origin/<default>
   ├── agent/126-add-bar   ──►  PR into origin/<default>   (concurrent, no contention)
   └── agent/127-baz       ──►  PR into origin/<default>

upstream PR = a manual branch, never an agent PR
```

The fork's **default branch is the integration branch**. There is no separate
staging branch and none is needed:

- fullsend runs N issues → N `agent/<issue>-<slug>` branches → N PRs into the
  default branch with per-issue concurrency. Parallel streams are native.
- The code agent can only open PRs **inside the fork**
  (`gh pr create --repo ${REPO_FULL_NAME}`). Nothing can reach upstream
  automatically — cross-repo PR creation exists only for scaffold delivery.
- There is no push-without-PR mode: every successful code run ends in a
  fork-local PR.

## Why the clean-mirror topology is impossible

Do not try to keep `origin/main` a pure mirror with fullsend files on a side
branch. Three independent blockers, all source-verified:

1. **PR events read config from the PR's base branch**
   (`github.event.pull_request.base.sha`), with **no fallback** to the default
   branch. A PR into a branch that lacks `.fullsend/config.yaml` runs the
   whole PR-side pipeline config-blind on built-in Vertex `opus` defaults —
   which this fleet has no credentials for, so it fails.
2. **The code agent cuts its branch from the default branch**, not from the
   PR base. A staging base that diverges from default produces diffs
   containing everything default has that the base lacks — including
   `.fullsend/` itself.
3. `fullsend github setup` commits to the repository's **default branch**
   only; there is no branch flag.

Merging an agent PR into a "clean" branch also permanently imports the
default branch's fullsend commits — the pollution is cumulative, not a
one-off diff artifact.

## Day-to-day

### Running an agent on a fork issue

File the issue in the fork (or `/fs-code` on an existing one). The agent
commits to `agent/<issue>-<slug>` and opens a PR into the fork's default
branch. Review runs **only** when you comment `/fs-review` (fork profile
trigger) — a fork PR costs nothing until you ask.

### Producing the upstream PR (the one manual step)

The agent branch history is `[upstream] → [fork fullsend scaffold] → [agent
commits]`. A plain `git rebase upstream/main` replays the scaffold commits
too. You must cut them explicitly:

```sh
git fetch upstream
git switch -c pr-125 origin/agent/125-fix-foo
# find the first agent commit (the parent of it is the scaffold)
git log --oneline upstream/main..HEAD
git rebase --onto upstream/main "$(git rev-list --reverse upstream/main..HEAD | head -1)^"
git push -u origin pr-125
```

`--onto` is mandatory. Verify before opening the PR:

```sh
git diff upstream/main..pr-125 -- .fullsend .github/workflows/fullsend.yaml   # must be empty
```

Then open `origin/pr-125 → upstream:main` by hand. The fork's fullsend never
sees that PR (pull_request events fire in the repository that owns the PR),
so there is no review loop on it — review it yourself or in the fork first.

### Syncing the fork default with upstream

The default branch carries the fullsend commits on top of upstream, so a
fast-forward is impossible. Merge instead:

```sh
git fetch upstream
git switch <default>
git merge upstream/main          # keeps fullsend commits on top
git push
```

## Noise profile (what the fork entries in repos.yaml set)

| Setting | Effect |
|---|---|
| `tracker: github: {}` (defaults) | no issues filed into `fullsend-ai/*`; without it triage/retro file issues upstream by default |
| `TRIAGE_AUTO_CODE: discretionary` (runner + sandbox) | triage never auto-promotes to ready-to-code unless the agent explicitly judges the issue ready |
| review `trigger` CEL (comment `/fs-review`) | review never runs automatically on push/open; opt-in per PR. Trade-off: fix-agent pushes also stop re-triggering review until fullsend#8329 |

Available but unset: `kill_switch: true` (halt everything),
`agents: [{name: review, enabled: false}]` (disable a stage), the
`fullsend-no-fix` label (blocks auto-fix only), `status_notifications.*`
(comment/reaction noise).
