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

## Deploy setup

Add a repo secret named `ROBLOX_API_KEY` under Settings > Secrets and variables > Actions.
Create the key under your user account, not a group, with the `universe:publish` permission for this game.

## Working locally

1. Install Rojo 7.8.1 and its Studio plugin (`rojo plugin install`).
2. Run `rojo serve` in this folder.
3. In Studio, open the Rojo plugin and click Connect.

Edit scripts in this repo, not in Studio.

## Movement test gym

A local test place with labelled pieces and a movement readout. Never publish it or save it to
Roblox. Run `scripts/install-tools.sh` once, then on a Mac:

```
.tools/rojo build gym.project.json --output build/gym.rbxl && open build/gym.rbxl
```

On Windows, build and then double-click `build/gym.rbxl`. Press Play in Studio.

To change it, edit the layout at the top of `tools/map/build_gym.py` and run
`python3 tools/map/build_gym.py`. It writes `tests/gym/map`; don't edit that by hand.

## Changing the map

The files in `map` and the picture in `docs/maps/school.svg` are generated. Don't edit them.

1. Edit the layout at the top of `tools/map/build_map.py`.
2. Run `python3 tools/map/build_map.py`. It checks the generated parts and writes nothing if a check fails.
3. Commit the script together with its output. `python3 tools/map/build_map.py --check` fails if they differ.

Terrain isn't included. Roblox's publishing API also doesn't update unions (`PartOperation`),
`SurfaceAppearance`, `EditableImage`, `EditableMesh` or `BaseWrap`.
