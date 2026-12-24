---
name: release
description: Publish the week's work - gather what is on develop, have the user check it, merge it into main and confirm Roblox published it.
disable-model-invocation: true
---

# Release develop to the live game

Merging to `main` publishes to real players. Merge only after the user approves this release in this
conversation. Never change GitHub's rules or the checks to get a release through.

Keep progress in `build/release.md` (ignored by Git): the pull requests included, the release branch,
the tested commit, the results, and the current step. Update it at the end of every step.

## Resuming

If a `release/` branch isn't merged into `main` yet, a release was interrupted. Show the user where it
stopped and continue it instead of starting another. If the branch has changed since the tested
commit, or `develop` has new work the user wants included, test again from step 2.2. If the release was
merged but no publish was confirmed, go to step 4.2.

## 1. Gather

`git fetch origin`. If `git log origin/main..origin/develop` is empty, say there is nothing to release
and stop. Otherwise list the pull requests merged into `develop` since the last release, and collect
from each one its criteria and everything it marked NOT VERIFIED.

## 2. Build and test

1. The working tree must be clean. Create `release/<YYYY-MM-DD>` from `origin/develop` (add `-2` and so
   on if it exists), then merge `origin/main` into it so GitHub sees it as up to date.
2. Run `scripts/check.sh build/release.rbxl`.
3. Start an `acceptance-auditor` subagent with the criteria from every pull request, the branch name,
   the base branch (`origin/main`) and the absolute path to `build/release.rbxl`. Features that passed
   alone can break each other, so have it test them together.
4. If anything fails, stop the release. Fix it on a branch from `develop` with its own pull request
   into `develop`, then start again from step 1. After 2 failed rounds, stop and show the user.

## 3. Ask the user

Push the release branch and open a pull request into `main` titled `Release <YYYY-MM-DD>`, listing the
features and test results. The repo is public, so leave out private ticket details. Wait for the Check
workflow to pass.

Show the user what players will get, the test results, and each NOT VERIFIED item with steps to check
it in `build/release.rbxl`. Ask them to approve publishing. Unchecked items are theirs to accept.

## 4. Publish

1. `gh pr merge <number> --merge --match-head-commit <sha>`, using the commit that was tested.
2. Wait for the Deploy workflow on `main` and confirm it says `Published version`.
3. If it fails, read the log. Roblox still has the last published version. Re-run it once if the cause
   was temporary, such as a network error. For a code problem, go back to step 2.4. For a key or
   permission problem, tell the user what to change: never handle the key.

Finish with the pull request link, the published version, and what changed for players. Servers that
are already running keep the old version until they close or the user restarts them.
