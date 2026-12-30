# Training blocks

Someone who comes back after an injury or a long break is much weaker. Compared with their old self, every suggested weight is too heavy and every graph points down. A training block starts over: from then on, what the app shows is from that block only.

## Model

A block is a **start time**, with an optional name and an optional carry-over percentage. It is a filter, `session.startTime >= block.start`. Nothing is deleted or moved, so starting one can be undone.

- Blocks live in the settings, not in Isar, so backups carry them. Test mode starts without one.
- No block means everything is in view. The current block is the latest one whose start is not in the future.
- A block can be backdated, but never to before the current block's start, and never while a workout runs.

## What follows the block

Everything the person sees about their training: graphs, the recent workouts on Home, suggested weights and "last time", Up next (a new block starts the split at its first day), and the Exercises and Splits tabs. History shows the block first and reveals the rest in place.

The saved graphs read every workout and show both: This block leads by default, with the best ever beside it, or the other way around.

## What ignores the block

- **Gym factors.** A machine's ratio between two gyms does not change with the lifter's strength.
- **PRs.** A PR beats everything before it, not only this block. A record of the block alone is called a Block PR.
- **The body on Home.** It says what the last 7 days trained, and a muscle does not rest because a new block started.
- **Backups, exports and restores.** They hold everything.
- **Whether an exercise can be deleted.** A workout before the block still needs its name.
- **The exercises offered for a movement.** Which ones you usually do has nothing to do with the block.

A new read of sessions has to pick a side. When in doubt it follows the block; add it here if it does not.

## Carry-over

A block starts fresh, with no suggestions, or from a percentage of the last weights. Then an exercise not done yet in the block suggests its last performance before it, scaled and rounded to a weight that can be loaded, reps unchanged. An assisted (negative) weight is help and is not scaled: without the body weight, any other amount of help is a guess. It never comes out as less help than before, and when nothing was scaled it keeps its date instead of the percentage. The first set logged in the block takes over. Where a date would stand, the app says "From your last block at 80%", so a scaled number is never taken for something that was lifted.

## Asking for one

After 42 days without a workout, starting one first asks whether to begin a new block. Both answers start the workout. Closing the sheet starts nothing, and the next start asks again. Once answered, the question does not come back for the same break.
