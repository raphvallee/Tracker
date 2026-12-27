# Machine weights across gyms

100 kg on one leg press is not 100 kg on another. The app measures how two gyms' machines compare and carries weights over, or shows nothing when it cannot know. The code is [`gym_equivalence.dart`](../../tracker/lib/domain/services/gym_equivalence.dart); its doc comments have the exact limits.

## What converts

Only machines and cables, and never a timed exercise. Plates and dumbbells weigh the same everywhere.

A **factor** is home kilograms per kilogram on that machine. At 0.9, 100 kg there counts as 90 kg at home. Home is always 1.

**A factor belongs to one pair of machines.** There is no factor for a whole gym, because two machines of the same gym share no ratio. A machine that is not measured has no factor, and then nothing converts: no suggestion, no last time, no comparison. Showing the unconverted weight would be a confident wrong number.

A deleted gym is as unknown as an unmeasured one. So is a workout with no gym, once any gym is saved, including those logged before the first one was added. With no gym saved, only workouts without a gym compare: those of deleted gyms stay out, even after the last one is deleted. Weights are brought to the home gym, or to the first one should none be marked. Within one gym a machine always compares with itself. `machineWeight` is the one place that decides this: ask it, never read a missing factor as 1.

## Only logged workouts give a factor

**Never ask the person for a ratio, and never word one as how a weight feels.** "100 kg here feels like 80 kg there" is a guess. Nobody can tell a machine's ratio by feel, and a field that asks for it turns the guess into a fact that then moves suggestions, graphs and PRs. There is no way to set or adjust a factor by hand, and no pulley setting either: a new feature must not bring one back.

The mechanics explain why machines differ, but they are not an input. A 2:1 pulley takes about half the force of a 1:1 one at the same stack weight, while cams, levers and friction follow no number the app could look up. Logged sets already contain all of it.

In the UI and in code, say what a weight converts to or counts as, and what it was estimated from.

## How it is estimated

Each workout elsewhere is set against the estimated 1RM the person had **at home on that day**, read from the home workouts around it. Getting stronger between two visits is then not mistaken for a lighter machine.

- The home trend is only read between two home workouts, never past the last one. A workout after it waits for the next one at home, so nothing assumes progress.
- The factor is the recency-weighted median of those comparisons, so one odd day does not move it much.
- Sets above 15 effective reps are left out, as for every 1RM ([one-rep max](./08_one-rep-max.md)).
- A rated set counts the reps it had left, as for every 1RM, whatever the effective reps setting says. That setting only adjusts the sets still to log on a converted machine.

The range goes up to 5 to 1 either way round, because pulleys really do differ that much. A factor outside it is skipped by the estimate and left out of a backup.

## Another home gym

Every factor is measured against the home gym, so making another gym the home gym drops them all and estimates them again.

## When it is worked out again

`refreshGymFactors` reads **all** sessions, training blocks or not: a machine's ratio does not depend on how strong you are. Call it after anything that changes past workouts or how sets are read: a workout ends, a past one is saved or deleted, a restore, a change to whether an exercise converts, another home gym. One workout at home moves the trend every other gym is measured against, so every gym is worked out again.
