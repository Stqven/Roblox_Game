# School style kit

The look of Tarn Hollow Middle School, home of the Herons: an American middle school, a little worn
and not wrecked. The [look board](concepts/school-style.svg) shows it. The kit is **a draft until
the owner approves it**, and none of it is in the live build.

## Rules

- Colours (RGB): teal `24,92,92`, gold `226,178,74`, cream `238,232,214`, ink `28,34,36`.
- Small text is ink on cream, ink on the worn plate `196,187,163`, or cream on teal. Gold on teal is
  for large lettering only.
- No gold on walls below 4 studs: yellow strips there mark slide gaps.
- No red, maroon or dark brown wear, so that nothing looks like blood. Stains are pale tea
  `205,190,150`, never darker than `175,160,120`. The [content rules](content-rules.md) apply.
- Wear on a wall is above y 9 or on a bank of lockers, so jump and slide surfaces stay clear.
- The test hallway has exactly three signs of neglect: a stained ceiling tile, peeling paint and a
  dented locker.
- School-coloured lockers are for the test hallway only. The real halls keep their wayfinding
  colours, using the same tintable locker texture.
- Nothing on a wall, floor or ceiling stands out more than 0.1 studs or collides. No custom meshes.
- No task items exist yet. The cream "SAMPLE ITEM" card stands in for one, so the ticket that adds
  real items must repeat the reading check.

## Files

| File | Makes |
|---|---|
| `python3 tools/kit/draw_board.py` | The look board |
| `python3 tools/kit/build_textures.py` | `kit/textures`: the 16 images |
| `python3 tools/kit/build_hallway.py` | The hallway, greybox, swatches and `kit/materials` |

Each takes `--check`, which fails if its committed output is stale. Don't edit the output by hand.
`kit/image_ids.json` holds the asset id of each image, or `null` until it is uploaded. While an id is
missing, the parts that would use it stay built-in Roblox materials and no decal is made.

The built-in version is not the final look. Don't use it for the tester check or for the final
approval of the hallway.

## Look at it on a computer

```
.tools/rojo build school-kit.project.json --output build/school-kit.rbxl && open build/school-kit.rbxl
```

Press Play. The buttons, or keys 1 to 5, go to the hallway, the greybox, the swatches and the
reading spot, and measure.

## Before uploading

The person who owns the live game may not be the person doing the upload. **Agree first which account
uploads the images.** Images are private by default, and the live game must be able to use them, so
upload them with the account or group that owns the live game, or grant that game permission to use
them. An image can't be changed after upload: a changed one gets a new id.

## Steps for a person

An agent never does these.

### Make the private test game

A phone can't open a local file, so this needs one private game on Roblox. It is the only exception
to the README's rule about testing locally.

1. On a Mac, in the repo folder, run the build command above.
2. In Studio, publish it to Roblox as a **new** game named "School Kit Test". **Never pick the
   existing live game**: publishing over it replaces it.
3. Publish under the account or group agreed above.
4. Leave it private. New games are private by default.

### Upload the images

5. In Studio choose Window > Asset Manager.
6. Click the import button and choose every PNG in `kit/textures`.
7. Wait for moderation, usually within a few hours.
8. For each image, right-click it and choose Copy Asset ID. If it is listed as a Decal, use the id of
   its Image, not the Decal.
9. Paste each number beside its name in `kit/image_ids.json`, and add it to the image's row in
   [assets.md](assets.md). The hallway script fails until every id is listed there.
10. Run `python3 tools/kit/build_hallway.py`, then build again. Publish over **School Kit Test** only.
11. If an image is rejected, don't upload it again. Report which one, so that it can be redrawn.

Then check in Studio that the floor and ceiling tiles line up with the walls and the ceiling bars,
that the three decals show the right pictures, and that nothing looks glossy or wet.

### Test on the phone

12. Sign in on the phone with the account that owns School Kit Test and open it.
13. Tap Reading spot. Check that you can read 109 to 116. Tap Swatches to check each worn panel's
    number and card from 15 studs.
14. Close other apps, set a fixed graphics level, tap Measure and leave it still for about 4 minutes.
15. Screenshot the result. Note the phone model and graphics level.

The hallway passes if Kit minus Grey is under 2 ms for the frame, render CPU **and** render GPU
times. A frame time held at the phone's frame cap isn't a pass on its own. If the script says a unit
is unclear, don't read that number as milliseconds. If the two halls' numbers swing by more than 1 ms
between tries, let the phone cool and repeat.

If it is over 2 ms, cut in this order: decals, locker slats, floor lines, then texture size to 256.

### Testers and approval

16. Find 10 people who haven't seen it. Each walks the hallway for 60 seconds. Ask "What place is
    this, and in which country?" and then "New, neglected or destroyed?" At least 8 must say an
    American school **and** neglected. Run it on your own phone or computer, so that nobody else
    needs access.
17. The owner comments on the ticket: "I approve the look board and the test hallway", or what to
    change.

## Results

Leave a row blank until a person has done it. No names.

| Check | Result | Date |
|---|---|---|
| The owner approves the look board | | |
| The owner approves the test hallway | | |
| Testers who said American school and neglected, out of 10 | | |
| Locker numbers and the sample card read from 15 studs on the phone | | |
| Phone model and graphics level | | |
| Frame time, Kit minus Grey | | |
| Render CPU time, Kit minus Grey | | |
| Render GPU time, Kit minus Grey | | |
| Images uploaded under the agreed account and passed moderation | | |
