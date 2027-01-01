---
name: art-direction
description: Turn an idea, a complaint about how something looks or moves, or a reference picture into a specific design brief, worded as a senior Roblox designer would write it. Use when the user describes a look, movement, sound or feel in everyday words, shares a picture or clip as a reference, or asks for design wording.
argument-hint: <idea, or what looks wrong, with any pictures>
---

# Art direction

Idea: $ARGUMENTS

Turn what the user said or showed into a brief that someone could build from and check without asking
what was meant. Write as a senior Roblox designer: name the thing by its proper term, give a number
with a unit, and say how to tell that it is right.

This skill writes the wording. If the user also asked for the change itself, write the brief first and
then build to it. Otherwise stop after the brief.

## 1. Look before writing

- **Pictures and clips:** open every one. Say what is really in it: silhouette, proportions, pose, line of
  action, value and colour, light, materials, framing. Keep that apart from what you guess it is for. If a
  picture can't be opened or shows something else than the user says, tell them.
- **Something that is already in the game:** find it in the repo and look at it as it is now, in Studio,
  in Blender or on the design page. Measure the fault, and find its cause. Never describe a fault from
  memory.
- **What is settled:** read `docs/content-rules.md`, `docs/school-kit.md`, the drawings in `docs/concepts` and
  the values in `src/shared/GameConfig.luau`. A value marked SET, and anything the owner approved, stands
  unless the user is changing it now. Say so when they are.

## 2. Translate

Keep the user's intent and put it in exact terms. Use the rows that fit:

| Area | Say it in |
|---|---|
| Character | silhouette, proportions, shape language, R15 part or bone names, studs |
| Animation | key poses, line of action, arcs, overlap, weight, contact, joint angles in degrees, clearance in studs, loop length in studs or seconds |
| Space and props | footprint and height in studs, sight lines, running width, landmark, collision, Roblox material |
| Light and colour | value range, key and fill, colour temperature, saturation, one accent, hex or RGB |
| Effects and sound | what triggers it, attack, hold and release in seconds, radius in studs, loudness against footsteps |
| Interface | anchor, scale against the screen, text size, contrast, touch target, reading distance and time |

- **Everyday words become something visible.** "Creepy" isn't a spec. "Head stays level while the shoulders
  roll 5 degrees late" is.
- **Measure by our own scale.** Avatars are 5.5 studs tall, a Student's eyes are 4.5 studs up, and the
  Chaser's model has far longer arms than an avatar. The game is in first person and the school is dim, so
  judge everything from a player's eyes, at the distance and for the time they see it.
- **Mark every number:** *measured*, *set* (already decided) or *starting value*. Never pass off a
  starting value as a fact. Look up a Roblox limit or property you aren't sure of.
- **A reference gives a direction, not a copy.** Take its principle, such as its weight, contrast or rhythm.
  Never trace it, and never carry over a character, logo, name or other thing from a show or game.
- **Don't invent** story, rules or a new look. If the idea can mean two things that would be built
  differently, show both in one line each, recommend one and ask. Otherwise pick the sensible reading and
  say that you did.

## 3. Write the brief

Keep it to one screen. Leave out a part that has nothing to say.

**<Name of the piece>**

- **You said:** the user's idea in one plain sentence.
- **Design intent:** what the player should read or feel, and when.
- **What is wrong now:** the measured fault and its cause. Only for something that exists.
- **Direction:** 3 to 7 exact statements in the terms above, the most important first.
- **Keep:** what must not change.
- **Avoid:** the likely wrong results, each as something that can be seen.
- **Done when:** checks that pass or fail, each with a number or a fixed view to compare.
- **For you to decide:** open choices with a recommendation. At most 3.

After it, explain in a sentence or two what the brief means in everyday words, so that the user can say
whether it is what they had in mind. Explain any term they may not know.

## Example

> **You said:** "her arms cross weirdly when she walks"
>
> - **Direction:** Keep a gap of at least 0.1 studs between each forearm and the dress through the whole
>   loop *(starting value)*. Each hand stays on its own side of the chest's midline. The swing runs front to
>   back beside the hips, with the elbow leading and the hand following late.
> - **Keep:** her step length and speed, so that her feet don't slide.
> - **Avoid:** arms held out stiffly like a scarecrow to gain the gap.
> - **Done when:** the gap holds on every frame on her own model, and the arms read as two separate
>   shapes from the front at 20 studs.

## Rules

- `docs/content-rules.md` wins over any reference. If the idea goes past it, say which rule, and offer the
  closest version that fits.
- The repo is public. Leave out names, private ticket details and links to private pages, and don't commit
  a picture the user shared unless they ask and it is theirs to share.
- To put the wording into a ticket, a file or the design page, ask first, unless the user already asked.
