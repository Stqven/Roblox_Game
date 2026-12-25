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
| `gym.project.json` | The movement test gym, a local test place |
| `school-kit.project.json` with `tests/school-kit` | The school style kit's test hallway, never published to the live game |
| `tests` with `test.project.json` | Test-only scripts, never published |
| `hud.project.json` | The HUD test place: run it as a multiplayer test with 1 player, as a plain Play skips the two-client checks. Never published |
| `spawn.project.json` | The spawning test place, with `tests/spawn`: run it as a multiplayer test with 6 players, and again with 2. Never published |

## Deploy setup

Add a repo secret named `ROBLOX_API_KEY` under Settings > Secrets and variables > Actions.
Create the key under your user account, not a group, with the `universe:publish` permission for this game.

## Working locally

This project uses Rojo with Git: Git owns the code. Rojo is a community tool that Roblox doesn't maintain.

**Rojo overwrites code edited in Studio.** Edit scripts in this repo, never in Studio.

There is no separate Dev game. Each person tests a local build in Studio. The only game on Roblox is the
live one: never connect Rojo to it, or save or publish to it from Studio. Keep it private until release.
The one exception to local testing is a separate private game that a person makes for the
[school style kit](docs/school-kit.md) phone test. Never publish that test place to the live game.

Once per person:

1. Clone this repo and run `scripts/install-tools.sh`. It puts Rojo and the other tools in `.tools/`.
2. Run `.tools/rojo plugin install`, then restart Studio.

Each time you work:

1. Create a branch from `develop`.
2. Run `scripts/check.sh build/dev.rbxl`, then open `build/dev.rbxl` in Studio.
3. Run `.tools/rojo serve` in this folder and leave it running.
4. In Studio, open the Rojo plugin and click Connect.
5. Run `scripts/check.sh` again before you open a pull request into `develop`.

## Movement test gym

A local test place with labelled pieces and a movement readout. Never publish it or save it to
Roblox. Run `scripts/install-tools.sh` once, then on a Mac:

```
.tools/rojo build gym.project.json --output build/gym.rbxl && open build/gym.rbxl
```

On Windows, build and then double-click `build/gym.rbxl`. Press Play in Studio.

To change it, edit the layout at the top of `tools/map/build_gym.py` and run
`python3 tools/map/build_gym.py`. It writes `tests/gym/map`; don't edit that by hand.

## School style kit

The look and lamp sound of the school, shown in a dim test hallway beside a greybox copy of it. The rules, the steps only a
person can do and the results are in [docs/school-kit.md](docs/school-kit.md).

```
.tools/rojo build school-kit.project.json --output build/school-kit.rbxl && open build/school-kit.rbxl
```

To change it, edit `tools/kit/build_hallway.py` and run it again. Don't edit `tests/school-kit/map` by
hand.

## Changing the map

The files in `map` and the picture in `docs/maps/school.svg` are generated. Don't edit them.

1. Edit the layout at the top of `tools/map/build_map.py`.
2. Run `python3 tools/map/build_map.py`. It checks the generated parts and writes nothing if a check fails.
3. Commit the script together with its output. `python3 tools/map/build_map.py --check` fails if they differ.

Terrain isn't included. Roblox's publishing API also doesn't update unions (`PartOperation`),
`SurfaceAppearance`, `EditableImage`, `EditableMesh` or `BaseWrap`.
