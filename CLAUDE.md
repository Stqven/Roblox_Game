# Roblox_Game

A Roblox game built from this repo with Rojo. README.md covers the layout and setup.

- **A merge to `main` publishes the live game.** Features branch from `develop` and merge back into
  it through a pull request. `develop` goes to `main` about once a week with the release skill, and
  only when the user approves it. GitHub blocks merging into either until the `check` job passes.
- The repo is the source of truth. Changes made only in Studio are lost on the next build.
- Run `scripts/check.sh` before calling a change done: build, format, lint and types. Fix failures
  instead of weakening the checks.
- The server decides anything that matters: currency, damage, purchases, rewards. Check every value a
  client sends, including its type and how often it comes.
- A failed load must never overwrite saved player data, and existing saves must stay readable.
- In `default.project.json`, position parts with `CFrame`. Rojo silently drops `Position`.
- If a request could mean different things in the game, ask first.
