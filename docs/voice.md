# Proximity voice and Quick Words

## Who hears whom

These are temporary defaults that haven't been confirmed yet.

- A player who is still in (in the lobby or in the round) is heard by anyone near their body: full
  volume within 7 studs, fading to silent at 50. The 7 is temporary.
- The Chaser hears and is heard like anyone else.
- A caught player is heard only by other caught players, at the same volume wherever they are. They
  still hear the living who are near whoever they watch.
- A Student who dies or resets during a round counts as caught.
- Talking isn't noise: the Chaser gets no marker from a voice.
- Nothing in the game depends on voice. A player without it can play a whole round.

Only players whom Roblox lets use voice, and who Roblox lets hear each other, do.

## What the server builds

Roblox's default voice setup is off (`default.project.json`), and `VoiceService` builds this instead:

- `AudioDeviceInput` under each player: their microphone, with the list of who may hear it.
- `VoiceEmitter` in the root part of each player who is still in, wired from their microphone.
- `VoiceOutput` under each caught player, wired from every other caught player's microphone.

Each player's own screen removes the wire to their own emitter, so they don't hear themselves.
`voice.project.json` checks all of this without real voices.

## Quick Words

One category, **Coordination**, with these 12 phrases:

1. Need help
2. Enemy nearby
3. Enemy is far away
4. Follow me
5. Wait here
6. Stay quiet
7. Run
8. Distracting the enemy
9. Doing a task
10. Task complete
11. Tasks almost done
12. Ready

Custom categories replace Roblox's default ones. The **General** category stays.

### Add them in Creator Hub

1. Go to [Creator Hub](https://create.roblox.com/dashboard/creations) > the game > **Configure** >
   **Chat** > **Quick Words**.
2. Add the category `Coordination` and the 12 phrases.
3. Until you publish they are a **Draft**. Publish, and each shows **Pending** while Roblox checks it,
   then **Published**.
4. If one shows **Not approved**, read the reason on its row, rewrite the phrase and publish again.
   Then update the list above.

## Testing with people

### Before you start

1. In Studio, open **File > Experience Settings > Communication** and enable voice. The place must allow
   at most 100 players. After a change here, publish again and restart the servers.
2. The build must be in a published place: either the live game after a release, or a separate private
   test game. Never publish a test build to the live game.
3. Join with an account that can use voice and check that the microphone button appears. If it doesn't,
   first check that the account has voice in another game and that step 1 is done. If both are right, the
   cause may be that `EnableDefaultVoice` is off: Roblox's docs don't agree on whether microphones still
   work then. Stop there and report it.

### AC1: a voice fades with distance

You need two accounts that can use voice and can hear each other, and a third player, because a round
needs 3. Do it during a round with both still in, in a long hallway: the lobby is too small to walk far
enough.

1. Stand 5 studs apart. One player talks steadily.
2. The other walks away to 60 studs and back. The voice should get quieter, be gone by 50 studs, and
   come back.
3. Repeat in a round with the listener as the Chaser.
4. Neither player should ever hear their own voice.

### AC2: a living player never hears a caught one

You need at least 4 players, with voice for the two who get caught and at least one who stays in.

1. Start a round. Get two Students out: one caught by the Chaser, and one by resetting.
2. Both talk while the players still in listen, from near and far, and also right beside the reset body.
   Nothing should be heard. The two caught players should hear each other.
3. Keep talking across the round's end. Nothing should reach the living until the talkers are back in
   the lobby, where they are heard by distance again.

### AC3: no voice, and a Quick Word

Use an account without voice. Do this on a computer and on a phone.

1. Play a whole round, from the lobby to the results.
2. While alive in the round, send a Quick Word, and have another player confirm they see it.
3. On a computer the game locks the mouse in first person. Check that `/` opens the chat, that a Quick
   Word can really be chosen, and that a click on it doesn't make the Chaser grab.

### AC4: Quick Words are Published

In Creator Hub, on the **Quick Words** page, all 12 phrases show **Published**.

### Also worth a look

- Two accounts whose age groups are far apart: can they hear each other and read each other's words?
- Does the Chaser read Students' Quick Words in the **Here** and **Global** tabs?
- Does a chat bubble give away a hiding Student?
