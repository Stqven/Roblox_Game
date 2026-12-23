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
| `map.rbxm` (optional) | Workspace > Map |
| `default.project.json` | Maps the folders above, plus the baseplate and spawn |

## Deploy setup

Add a repo secret named `ROBLOX_API_KEY` under Settings > Secrets and variables > Actions.
Create the key under your user account, not a group, with the `universe:publish` permission for this game.

## Working locally

1. Install Rojo 7.8.1 and its Studio plugin (`rojo plugin install`).
2. Run `rojo serve` in this folder.
3. In Studio, open the Rojo plugin and click Connect.

Edit scripts in this repo, not in Studio.

## Adding a map

1. In Studio, group everything into one Model or Folder.
2. Right-click it, save it to a file as `map.rbxm` in this folder, and commit it.

Terrain isn't included. Roblox's publishing API also doesn't update unions (`PartOperation`),
`SurfaceAppearance`, `EditableImage`, `EditableMesh` or `BaseWrap`.
