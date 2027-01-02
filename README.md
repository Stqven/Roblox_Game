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
| `body.project.json` | The first-person and body test place, on the gym map. Never published |
| `controls.project.json` | The keyboard and mouse controls test place. Never published |
| `coins.project.json` | Checks that a leaving player's coins are saved, with a stand-in data store. Never published |
| `roles.project.json` | The role test place, with `tests/roles`: run it as a multiplayer test with 3 players, and again with 1. Never published |
| `sprint.project.json` | The sprint test place, with `tests/sprint`, on the gym map. Never published |
| `stamina.project.json` | The stamina test place, with `tests/stamina`, on the gym map. Never published |
| `slide.project.json` | The slide test place, with `tests/slide`, on the gym map. Never published |
| `crash.project.json` | The crash test place, with `tests/crash`, on the gym map: run it as a multiplayer test with 3 players. Never published |
| `wall.project.json` | The wall run test place, with `tests/wall`, on the gym map. Never published |
| `grab.project.json` | The grab test place, with `tests/grab`, on the school map: run it as a multiplayer test with 3 players. Never published |
| `hold.project.json` | The hold and throw test place, with `tests/hold`, on the school map: run it as a multiplayer test with 3 players. Never published |
| `spectate.project.json` | The spectating test place, with `tests/spectate`, on the school map: run it as a multiplayer test with 4 players. With 3 it skips the checks that need a second Student to watch. Never published |
| `spectate-stream.project.json` | The same test place with only 128 studs of the school loaded round each player. It checks only that a far part of the school loads for a watcher. Needs 4 players. Never published |
| `voice.project.json` | The proximity voice test place, with `tests/voice`, on the school map: press Play, then run it as a multiplayer test with 4 players. With 3 it skips the checks that need two spectators. It kicks and adds players. Never published |
| `items.project.json` | The lost item test place, with `tests/items`, on the school map: run it as a multiplayer test with 3 players. It kicks a player. Never published |
| `vision.project.json` | The Chaser's sight test place, with `tests/vision`, on the school map: run it as a multiplayer test with 3 players, and again with 6. Never published |
| `sighting.project.json` | The minimap test place, with `tests/sighting`, on the school map: run it as a multiplayer test with 3 players. Never published |
| `mask.project.json` | The Chaser's screen mask test place, with `tests/mask`, on the school map: press Play, then run it as a multiplayer test with 3 players. Never published |
| `tests` with `test.project.json` | Test-only scripts, never published |
| `hud.project.json` | The HUD test place: run it as a multiplayer test with 1 player, as a plain Play skips the two-client checks. Never published |
| `tasks.project.json` | The shared task test place, with `tests/tasks`: run it as a multiplayer test with 3 players, and again with 6. Never published |
| `winner.project.json` | The round winner test place, with `tests/winner`, on the school map: run it as a multiplayer test with 3 players. It kicks and adds players. Never published |
| `spawn.project.json` | The spawning test place, with `tests/spawn`: run it as a multiplayer test with 6 players, and again with 2. Never published |
| `lobby.project.json` | The lobby, late joiner and leaver test place, with `tests/lobby`, on the school map: run it as a multiplayer test with 4 players. It kicks and adds players. Never published |

## Rounds, the lobby and leaving

Between rounds everyone waits in the lobby, a closed room away from the school whose sign shows the
round's state. A round needs 3 players.

- Someone who joins while a round is on waits in the lobby and is in the next round, never the running
  one. So does a caught Student who leaves and joins again.
- Survivors stay in the school for Results, then move to the lobby. Caught Students appear there at the
  same time.
- If the Chaser leaves during Preparing, another is chosen. Playing then starts at most 1 second late,
  so the new Chaser may arrive just after it begins.
- If the Chaser leaves during Playing, the round is cancelled. If Students leave, it goes on while the
  Chaser and one Student remain.

## Voice and Quick Words

Players with voice hear each other louder the closer they are, up to 50 studs. A caught player is heard
only by other caught players. Nothing in the game depends on voice. Quick Words are set up in Creator
Hub, not in this repo. [docs/voice.md](docs/voice.md) has who hears whom, the phrases, the Creator Hub
steps and how to test with real voices.

## Server size

A round is built for 6 players. Set the game's server size to 6 on the
[Creator Dashboard](https://create.roblox.com/dashboard/creations), under the place's settings. Scripts
can only read it, and a publish from this repo doesn't set it.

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

## Controls

| Key | Student | Chaser |
|---|---|---|
| Left Ctrl or C, while moving forward | Sprint | Sprint |
| Left Shift | Slide while sprinting | Slide while sprinting, otherwise quiet walk |
| E | Interact (not built yet) | |
| Left mouse | | Grab |
| Right mouse | | Throw the Student she is holding |
| G | | Let the Student go |
| Space | Jump, or jump off a wall in a wall run | Jump, or jump off a wall in a wall run |

A caught Student watches the rest of the round through the eyes of a Student who is still in. The left
and right arrows, or the buttons, change who that is. V swaps to fixed room cameras and back, for anyone
who finds the moving view uncomfortable. Its key is temporary until there is a settings screen.

Sprinting uses stamina, shown by the bar at the bottom of the screen. When it runs out, you can sprint
again once some of it has come back.

A slide starts only on the ground at 22 studs a second or more, costs 15 stamina and lasts up to a
second. The view drops, the body fits under a gap 3.5 studs high, and it can be steered a little. A
ring round the centre dot empties as it runs out. Where there is no room to stand at the end, the body
stays low until there is.

A Student has to hold Shift for the whole slide. Letting go sooner cancels it, a tap almost at once:
they stop and stand up for 0.4 seconds, pushing off the floor, while a bar under the centre dot fills.
They can't move, slide, jump, wall run or interact until it is over, and the sprint builds up again from
the start. In the air the pause waits for the landing, and under something too low to stand in they
crawl at walking speed until there is room. A grab ends it. The Chaser's slide always runs its full
length, whether or not Shift stays held.

A wall run starts by itself at the top of a jump beside a wall made for it, marked by a yellow stripe
at eye height. It needs a sprint behind it, at least 15 studs a second, with the move key held
forward. It costs 10 stamina, lasts 1.2 seconds at most and sinks a little. Sprinting goes on costing
stamina while the sprint key is held. Steering away from the wall or letting go of forward ends it,
and so does an inside corner, after which there is no other run until landing. The same wall can't be
run again before landing. The view leans away from the wall, unless the system's reduced motion
setting is on.

Space in a wall run, or within 0.15 seconds of one ending in the air, jumps off the wall, up and away
from it, for 10 stamina. Both roles can, twice before landing. Until the flight ends at a wall, on the
floor or in a new run, it can't be steered, though the player can look round. A third press, or one
without the stamina, does nothing and the run goes on. In the school the walls to run on are one side
of the gymnasium, the two walls of the gym hallway and the two of the 8th west link. In the hallways
the ceiling, 14 studs up, leaves too little height to jump from one wall to the other.

A Student who comes down 14 studs or more from the highest point of a fall is knocked down, as in a
crash, and is heard. A wall run on the way doesn't start the count again. A jump rises about 9.7
studs, not the 7.2 of `JumpHeight`, as the engine holds the take-off speed for a few steps. That
extra isn't counted (TEMPORARY), so a jump counts as 7.2, and it and one wall jump stay under 14; a
second wall jump and then the floor is over it. The Chaser never falls, nor does anyone in the
lobby, held, or in the first 2 seconds after spawning. A Student let go over a drop falls from where
they were let go.

After more than 0.2 seconds in the air every landing thuds and dips the view, for your own character
only. Reduced motion keeps the view still.

A wall can be run on if the part that collides is tagged `WallRunnable` and leans no more than 15
degrees. The stripe assumes the part is a block whose bottom is on the floor.

They work only for a player who is Alive in a round with a role. Each round one player is the Chaser
and the rest are Students, and everyone takes a turn.

The Chaser's grab catches the closest Student within 8 studs and 35 degrees of straight ahead, with
no wall or window between them. The Chaser then carries the
Student in front of her, face to face, at walking speed. She can throw them, which takes them out of
the round, or let them go. After 10 seconds without either they are let go. A Student who was let go
has a 2 second head start and can't be grabbed again for 3 seconds. Nothing the Student does ends a
hold.

In Studio only, these change who gets which role:

- To force a role, set the `ForceRole` attribute to `Chaser` or `Student` on a Player, in the server
  view, for example `game.Players.NAME:SetAttribute("ForceRole", "Chaser")`. It applies from the next
  Preparing until cleared and counts as a turn. If everyone is forced to Student there is no Chaser.
- For one against one, set `RoundMinPlayers` on Workspace to 2. With 1, a lone player is the Chaser
  unless forced.
- `LostItems = false` on Workspace leaves the lost items out, for tests that count tasks.
- `RoundAutoRoles = false` on Workspace stops roles being assigned, for tests that set them.

## Movement test gym

A local test place with labelled pieces and a movement readout, where every player is a Student who is
Alive. Never publish it or save it to
Roblox. Run `scripts/install-tools.sh` once, then on a Mac:

```
.tools/rojo build gym.project.json --output build/gym.rbxl && open build/gym.rbxl
```

On Windows, build and then double-click `build/gym.rbxl`. Press Play in Studio. The readout also times
each sprint: how long to top speed and how far in the first 1.5 s.

To change it, edit the layout at the top of `tools/map/build_gym.py` and run
`python3 tools/map/build_gym.py`. It writes `tests/gym/map`; don't edit that by hand.

The steps of its stairs, and of the school's, are only seen. Players walk on an invisible slope along
their front edges, because every step brakes someone who sprints.

## School style kit

The look and lamp sound of the school, shown in a dim test hallway beside a greybox copy of it. The rules, the steps only a
person can do and the results are in [docs/school-kit.md](docs/school-kit.md).

```
.tools/rojo build school-kit.project.json --output build/school-kit.rbxl && open build/school-kit.rbxl
```

To change it, edit `tools/kit/build_hallway.py` and run it again. Don't edit `tests/school-kit/map` by
hand.

## The principal's model

`tools/chaser` builds the Chaser's model, rig and chase run in [Blender](https://www.blender.org) 5.3.
On a Mac:

```bash
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
  --python-exit-code 1 --python tools/chaser/build_chaser.py -- build/chaser
```

It writes `principal.fbx` for Roblox, `principal.blend` to look at, and the textures, and it stops if she
is too heavy or her feet slide. Change the numbers in `model.py` (her look) or `run.py` (her run)
instead of the files it writes. Then write the game's copy of her, from the finished build:

```bash
/Applications/Blender.app/Contents/MacOS/Blender --background build/chaser/principal.blend \
  --python-exit-code 1 --python tools/chaser/roblox_model.py -- src/client
```

- `src/client/Principal.model.json` is her bones and meshes. The meshes and pictures are on Roblox, from
  model `102448165565371`. If her shape or textures change, upload the new FBX and copy the new ids, sizes
  and offsets into `MESHES` in `roblox_model.py`.
- `src/client/ChaseRunFrames.luau` is the pose of every bone in each frame of the chase run. The game
  plays it by the distance she covers, so a changed run needs no upload.

`ChaserLook` draws her over the Chaser's hidden avatar for everyone else, and `PrincipalFigure` poses her.
In her own view the Chaser sees her dress, arms, hands, legs and shoes, made of simple parts.

## Movement clips

Every player's body is moved by our own clips and not by Roblox's standard ones: standing, a walk, a
jog, a sprint, a slide, standing up from a cancelled slide, a jump, a fall, a landing, and the Chaser's
grab, throw and quiet walk, and how she spots a Student or notices a noise. Nothing starts that last one
yet. They are written as numbers in `tools/body/clips.py`:

```sh
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
  --python-exit-code 1 --python tools/body/build_body.py -- build/body
```

This checks the clips (feet that stay put, nothing under the floor, no snapping limbs, a slide that
fits the gaps, palms that reach the floor in standing up) and then writes
`src/shared/Movement/BodyClips.luau`. Nothing is written if a check
fails, and nothing has to be uploaded. In `build/body`, `--video` films a chase, `--chaser` her walk,
grab and throw, and `--quiet` her own model in her walk and quiet walk, noticing a noise and spotting a Student.

The Chaser's arms are far longer than a Student's, so her walk takes them from a clip of its own, `Prowl`, for
everyone but herself: on her own screen her hands would be out of sight. The checks also fail if an arm goes into
her dress or a hand crosses over while she stands, walks, sneaks, spots a Student or notices a noise. A grab and a
throw aren't checked for that.

`tools/body/figure.py` poses her model as `PrincipalFigure` and `ChaserLook` do in the game, to check and film
the quiet walk. Change them together.

- `src/client/BodyMotion.luau` picks and mixes the clips. Steps go by the distance covered.
- `src/client/Controllers/BodyAnimator.luau` puts them on each body. Every screen does this by itself,
  and it only turns joints, so speed, reach, sight and collisions stay the same.

## Motion test

```sh
.tools/rojo build motion.project.json -o build/motion.rbxl
```

Open it and press Play. It plays a made-up chase through the clips and checks that no limb jumps, then
that the joints of the real body follow. The result is in the output as `[MotionTest] DONE`.

## Chase run test

It checks the wild run: when it starts and ends, that her feet stay put on the floor, and that no part of
her goes through a wall. It also checks that the other player sees her quiet walk and how she spots them.
Press Play to check the figure on its own, in about 30 seconds. For the rest, run a multiplayer test with
2 players, with 75 ms of delay each way set in Studio's `NetworkSettings`. Set it back to 0 afterwards.

```
.tools/rojo build run.project.json --output build/run.rbxl
```

## Body, coin and controls tests

Build either one, open it in Studio and read the `PASS` and `FAIL` lines in Output:

```
.tools/rojo build body.project.json --output build/body.rbxl
.tools/rojo build coins.project.json --output build/coins.rbxl
.tools/rojo build controls.project.json --output build/controls.rbxl
```

Press Play for most checks. For the rest, use a multiplayer test with 2 players. For the body test's
facing check, or to run the controls test with delay, first set the inbound and outbound minimum delay in Studio's `NetworkSettings` to
75 ms each, and set them back to 0 afterwards.

## Sprint test

It drives the characters itself and prints `PASS` and `FAIL` lines. Press Play for the build-up
(1 player, a few minutes). For the delay measurement, set the inbound and outbound minimum delay to
75 ms each, use a multiplayer test with 2 players, and set them back to 0 afterwards.

```
.tools/rojo build sprint.project.json --output build/sprint.rbxl
```

## Stamina test

It drives one character itself and prints `PASS`, `FAIL` and `SKIPPED` lines. Press Play (1 player, a
few minutes). The delay check is skipped unless the inbound and outbound minimum delay are set to
75 ms each: run it again with them set, and set them back to 0 afterwards.

```
.tools/rojo build stamina.project.json --output build/stamina.rbxl
```

## Slide test

It drives one character itself and prints `PASS` and `FAIL` lines. Press Play (1 player, several
minutes), or use a multiplayer test with 2 players to slide into another player and check what their
screen draws. Run it again with the
inbound and outbound minimum delay set to 75 ms each, and set them back to 0 afterwards. To run some
sections only, set the `SlideTestOnly` attribute on Workspace to their names before Play, as printed
after `---`. The sections for letting go of Shift mid-slide start with `cancel`. Whether a tester can
tell that a slide is about to end with sound off, and whether they cancelled or finished one without
being told, are for people to judge.

```
.tools/rojo build slide.project.json --output build/slide.rbxl
```

## Crash test

It runs Students into walls and into each other by itself, and prints `PASS` and `FAIL` lines. Use a
multiplayer test with 3 players; a plain Play checks the walls only. Run it again with the inbound and
outbound minimum delay set to 75 ms each, and set them back to 0 afterwards. Whether the bump sound
tells a Student that it was a player and not the Chaser is for people to judge, and so is how fair it
feels when two friends who run together fall: the `FELL` lines give the speeds and angles.

The `drops` section checks hard falls with one player, in about two minutes. To run some
sections only, set the `CrashTestOnly` attribute on Workspace to their names before Play, as printed
after `---`, with commas between.

```
.tools/rojo build crash.project.json --output build/crash.rbxl
```

## Wall run test

It drives one character itself and prints `PASS`, `FAIL` and `SKIPPED` lines. Press Play (1 player,
several minutes). The prediction checks are skipped unless the inbound and outbound minimum delay are
set to 75 ms each: run it again with them set, and set them back to 0 afterwards. To run some sections
only, set the `WallTestOnly` attribute on Workspace to their names before Play, as printed after
`---`, with spaces or commas between. The wall jump's sections are `jump`, `jumpRules`, `ceiling`,
`jumpInterrupts`, `jumpView` and, with the delay, `jumpPrediction`. Whether the lean is
comfortable, the hand reads as touching, the steps sound sharper and the stripe is seen early is for
people to judge. So is whether first-time players land where they said they would: in
`gym.project.json`, a tester points at a landing spot, jumps off a wall, and someone else notes a hit
or a miss, 10 times each.

```
.tools/rojo build wall.project.json --output build/wall.rbxl
```

## Grab test

It moves the players and presses grab itself, and prints `PASS` and `FAIL` lines. Use a multiplayer
test with 3 players; with 2 it skips the checks that need two Students. Run it again with the inbound
and outbound minimum delay set to 75 ms each, and set them back to 0 afterwards. Whether a Student can
tell a hit from a miss by ear is for people to judge.

```
.tools/rojo build grab.project.json --output build/grab.rbxl
```

## Hold test

It grabs, carries, throws and lets go between three players, has the held Student try to cheat, and
prints `PASS` and `FAIL` lines. Use a multiplayer test with 3 clients.

```
.tools/rojo build hold.project.json --output build/hold.rbxl
```

## Lost item test

It picks up, carries, returns and drops items between three players, forces another carrier's prompt, has
the Chaser grab a carrier, and prints `PASS` and `FAIL` lines. It also breaks a locker in three ways to see
that no item is given to it, and walls in a start to see that the other Students keep their lockers.
It knocks a carrier down too, to see that E does nothing until they stand and that they keep the item.
Use a multiplayer test with 3 clients.

```
.tools/rojo build items.project.json --output build/items.rbxl
```

It works out where the locker's prompt is drawn against the number on the plate, for several screens and
distances, and compares that with the prompt Roblox really drew, in `PlayerGui.ProximityPrompts`. A
`NOT CHECKED` line means that Roblox didn't say where it drew it: then look at it.

Whether the number is easy to read while running, and how the labels and symbols look, is for people to
judge.

## Noise test

It makes each kind of noise in a real round and checks that it counts once, where the Student is, and not
too soon after another. It also checks who hears it, that a leaver's noise goes on, and that no remote
makes one, and prints `PASS` and `FAIL` lines. Its hard fall is a real one, from the gymnasium's
gallery. Use a multiplayer test with 3 clients. Whether the sounds fit, and how loud they should be,
is for people to judge.

```
.tools/rojo build noise.project.json --output build/noise.rbxl
```

In Studio only, set the `NoiseDebug` attribute on Workspace to `true` to draw where each noise was, its
kind and how far it carries, for 4 seconds. Every player sees it, so clear it again afterwards.

## Vision test

The server decides which Students the Chaser can see. Everyone else sees her sight as a solid cone,
drawn from the same numbers, and a spotted Student's own screen gets a red edge. The test moves the players and turns the
Chaser's camera itself, and prints `PASS` and `FAIL` lines. Use a multiplayer test with 3 players,
and again with 6 for the server time check. It takes a few minutes.

```
.tools/rojo build vision.project.json --output build/vision.rbxl
```

In Studio only, set the `ForceVision` attribute on Workspace to `Tunnel`, `Noise` or `Full` to give
the Chaser that vision. Clear it to go back to `Tunnel`. It changes the screen mask too.

To record lag cases, set the inbound and outbound minimum delay in Studio's `NetworkSettings` to
75 ms each, play, and note each time a Student felt hidden but was seen. Set them back to 0
afterwards.

## Minimap

Students have a small map of the school with north up and their own arrow. While any Student has the
Chaser in front of them, in sight and within 100 studs for 0.2 seconds, every Student's map shows her.
After that it shows a `?` where she was last seen, with the seconds since. The server decides this, and
sends no place for her while no Student sees her. Caught Students keep the map without an arrow.

The test moves the players and turns their cameras itself, and prints `PASS`, `FAIL` and `SKIPPED`
lines in the server's output, with what each client drew and was sent. Use a multiplayer test with 3
players. It takes a few minutes. The 0.5 second check is skipped unless the inbound and outbound
minimum delay in Studio's `NetworkSettings` are set to 75 ms each: run it again with them set, and set
them back to 0 afterwards. Whether the map reads well on a phone and the icons are clear is for people
to judge.

```
.tools/rojo build sighting.project.json --output build/sighting.rbxl
```

## Chase test

A spotted Student gives the Chaser `Full` vision and lets her run, until 3 seconds after she loses the last
one. Without a chase, holding sprint does nothing for her. The test moves the players and presses her keys
itself, and prints `PASS` and `FAIL` lines. Use a multiplayer test with 3 players. It takes about 2 minutes.

```
.tools/rojo build chase.project.json --output build/chase.rbxl
```

## Mask test

The living Chaser's screen is dark at the sides. In `Tunnel` the opening is wider than the cone she can
spot Students in, so that she can find her way. The test prints `PASS` and `FAIL` lines.

```
.tools/rojo build mask.project.json --output build/mask.rbxl
```

- Press Play to check what is drawn. On the baseplate east of the map, it puts bright copies of the
  character 30 degrees to each side, 20 and 55 studs away. To check another screen, switch device and
  then set the `MaskCheck` attribute on Workspace, from the client, to a new label.
  At 20 studs only the middle of the body is checked, as a body that close is wide enough to cross
  the edge of the opening. At 55 studs the whole body is.
- To run real rounds with 3 players and report each client's mask, run
  `game:GetService("StudioTestService"):ExecuteMultiplayerTestAsync(3, 3)` in the command bar.
- To hold one state for screenshots, set the `MaskHold` attribute on Workspace to `Tunnel`, `Noise`
  or `Full` before Play.

Comfort is for people to judge. Each tester plays the Chaser for 5 minutes with the mask on, then
rates their discomfort from 0 to 3. Nobody may rate it above 1.

## Lobby test

It joins and kicks players in each of the five round states, and prints `PASS`, `FAIL` and `SKIPPED`
lines. Use a multiplayer test with 4 clients. It adds new clients to replace those it kicks, and skips a
line, which is not a pass, if Studio won't add one. It takes several minutes.

```
.tools/rojo build lobby.project.json --output build/lobby.rbxl
```

## Changing the map

The files in `map`, the picture in `docs/maps/school.svg` and the minimap's copy in
`src/client/SchoolMap.luau` are generated. Don't edit them.

1. Edit the layout at the top of `tools/map/build_map.py`.
2. Run `python3 tools/map/build_map.py`. It checks the generated parts and writes nothing if a check fails.
3. Commit the script together with its output. `python3 tools/map/build_map.py --check` fails if they differ.

Terrain isn't included. Roblox's publishing API also doesn't update unions (`PartOperation`),
`SurfaceAppearance`, `EditableImage`, `EditableMesh` or `BaseWrap`.
