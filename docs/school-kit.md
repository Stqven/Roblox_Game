# School style kit

The look of the school: a real American middle school that has been left to rot, but not wrecked.
Dim, dirty and dull, lit by a few tired ceiling lamps. It is **a draft until the owner approves
it**, and none of it is in the live build. Studio screenshots of the test hallway are what gets
approved.

## Rules

- **Light:** dim, never black. Steady lamps, a few that flicker and some that are dead. A player must
  always make out the floor, walls, doorways, obstacles and a person about 40 studs away in the
  darkest part of the running line. No stretch of a hall depends on a flickering lamp.
- **Flicker:** an irregular dip on the client, sometimes a double one, never a strobe: always under
  3 flashes a second, never fully off, at most two such lamps in a hall and only one dipping at a
  time. Reduced motion, from the player's Roblox setting or the Calm lights button, stops the dips.
- **Lamp sound:** a faint hum from every working lamp and a tick from a flickering one as it dips,
  silent by 30 studs. Dead lamps are silent. It stays well under footsteps, which players listen for.
- **Surfaces:** built-in Roblox materials only, so nothing is uploaded. Real depth: recessed lockers,
  frames, skirting, a ceiling grid, pipes and lamp housings. Grime, water and rust are gradient
  frames on clear panels, at most 250 of them in the hallway.
- **Colour:** dirty and desaturated: yellowed grey walls, grimy blue-green, gold only as faded paint.
  No bright banners or cartoon mascot. A crest is small and faded.
- **Wear:** uneven and not repeating: missing and sagging ceiling tiles, chipped floor tiles, water
  streaks, rust, lockers with stove-in doors or hanging open, papers, fallen tiles, a tipped chair.
  Marks are soft: nothing that looks like a cut-out patch.
- **No blood, gore or bodies**, and nothing that could be read as blood. Brown water stains and rust
  are allowed where they clearly read as water or rust: stains are pale brown, start at the ceiling
  and stay above y 7; rust is a dull brown on metal. No red or maroon. The
  [content rules](content-rules.md) apply.
- **Chases:** clutter doesn't collide and stays off the running line and slide gaps. Both halls have
  the same colliding boxes.
- **Reading:** slide gap markers are painted yellow with a dark edge. Lettering is pale on a dark
  plate and dims with the room. Locker numbers have digits 0.37 studs tall (about 13 pixels at 15
  studs on a screen 720 high), so they must be checked on the phone in the dim.
- School-coloured lockers are for the test hallway only. The real halls keep their wayfinding
  colours.
- The "SAMPLE ITEM" card stands in for a task item. The game now has real ones, whose labels are drawn by
  `LostItemView`: repeat the reading check with them, and with the plates on the lockers.

## Files

`python3 tools/kit/build_hallway.py` writes the hallway and its greybox twin into
`tests/school-kit/map`; `--check` fails if they are stale. Don't edit them by hand. `fixture` in that
script makes a ceiling lamp for any room, `Grime` puts soft marks on any wall, and `tests/school-kit/client/LightFlicker.luau` flickers
the tagged ones. `LampSound.luau` beside it gives them their sound with the Audio API; the two audio
ids, the volumes and the distance curve are named at its top. The lighting settings are in `school-kit.project.json`.

## Look at it on a computer

```
.tools/rojo build school-kit.project.json --output build/school-kit.rbxl && open build/school-kit.rbxl
```

Press Play. The buttons, or keys 1 to 5, go to the hallway, the greybox and the reading spot, measure,
and switch calm lights.

## Cost on a phone

One lamp casts shadows, and there are about 240 grime frames, all see-through. If the hallway costs
too much, cut in this order: that lamp's shadows, the water streaks (`CLUSTER_STREAKS`), the rust
drips, bloom, colour correction, the other grime panels, floor tiles back to one floor, locker vents,
then lamps.

## Steps for a person

An agent never does these.

A phone can't open a local file, so the phone test needs one private game on Roblox. It is the only
exception to the README's rule about testing locally.

1. Build the place with the command above.
2. In Studio, publish it to Roblox as a **new** game named "School Kit Test". **Never pick the
   existing live game**: publishing over it replaces it. Leave it private.
3. Sign in on the phone and open it. Tap Reading spot: check that you can read 109 to 116 and the
   card, and that the yellow marker shows. Every number is small and dim: check them without zooming. Walk the hall: check that you can always see where to go.
4. With the sound on, walk the hall, also with headphones: check that the lamps hum quietly, that a
   dipping lamp ticks as it dips, that the dead ones are silent and that your footsteps are clearly
   louder than all of it. The hum was turned down after a first listen on a computer.
5. Close other apps, set a fixed graphics level, tap Measure and leave it still for about 4 minutes.
   Screenshot the result and note the phone model and graphics level.

The hallway passes if Kit minus Grey is under 2 ms for the frame, render CPU **and** render GPU
times. A frame time held at the phone's frame cap isn't a pass on its own. If the script says a unit
is unclear, don't read that number as milliseconds. If the two halls' numbers swing by more than 1 ms
between tries, let the phone cool and repeat.

### Testers and approval

6. Find 10 people who haven't seen it. Each walks the hallway for 60 seconds. Ask "What place is
   this, and in which country?" and then "New, neglected or destroyed?" At least 8 must say an
   American school **and** neglected.
7. The owner comments on the ticket: "I approve the test hallway", or what to change.

## Results

Leave a row blank until a person has done it. No names.

| Check | Result | Date |
|---|---|---|
| The owner approves the test hallway | | |
| Testers who said American school and neglected, out of 10 | | |
| Locker numbers, card and marker read from 15 studs on the phone | | |
| Lamp sounds are right and footsteps clearly louder | | |
| Phone model and graphics level | | |
| Frame time, Kit minus Grey | | |
| Render CPU time, Kit minus Grey | | |
| Render GPU time, Kit minus Grey | | |
