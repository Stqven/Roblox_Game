# Roblox_Game

Features merge into `develop`, which publishes nothing. Merging `develop` into `main` builds the game with [Rojo](https://rojo.space) and publishes it to Roblox.
**Each publish replaces the whole place**, so anything not in this repo is removed from it.

- Universe ID: `10793628463`
- Place ID: `90677642753722`

## Layout

| Path | In Studio |
|---|---|
| `src/server` | ServerScriptService > Server |
| `src/client` | StarterPlayerScripts > Client |
| `src/shared` | ReplicatedStorage > Shared |
| `map` (generated) | Workspace > Map |
| `default.project.json` | Maps the folders above, plus the baseplate |
| `tests` with `test.project.json` | Test-only scripts, never published |

## Deploy setup

Add a repo secret named `ROBLOX_API_KEY` under Settings > Secrets and variables > Actions.
Create the key under your user account, not a group, with the `universe:publish` permission for this game.

## Working locally

This project uses Rojo with Git: Git owns the code. Rojo is a community tool that Roblox doesn't maintain.

**Rojo overwrites code edited in Studio.** Edit scripts in this repo, never in Studio.

There is no separate Dev game. Each person tests a local build in Studio. The only game on Roblox is the
live one: never connect Rojo to it, or save or publish to it from Studio. Keep it private until release.

Once per person:

1. Clone this repo and run `scripts/install-tools.sh`. It puts Rojo and the other tools in `.tools/`.
2. Run `.tools/rojo plugin install`, then restart Studio.

Each time you work:

1. Create a branch from `develop`.
2. Run `scripts/check.sh build/dev.rbxl`, then open `build/dev.rbxl` in Studio.
3. Run `.tools/rojo serve` in this folder and leave it running.
4. In Studio, open the Rojo plugin and click Connect.
5. Run `scripts/check.sh` again before you open a pull request into `develop`.

## Changing the map

The files in `map` and the picture in `docs/maps/school.svg` are generated. Don't edit them.

1. Edit the layout at the top of `tools/map/build_map.py`.
2. Run `python3 tools/map/build_map.py`. It checks the generated parts and writes nothing if a check fails.
3. Commit the script together with its output. `python3 tools/map/build_map.py --check` fails if they differ.

Terrain isn't included. Roblox's publishing API also doesn't update unions (`PartOperation`),
`SurfaceAppearance`, `EditableImage`, `EditableMesh` or `BaseWrap`.
