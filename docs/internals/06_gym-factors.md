# Machine weights across machines and gyms

100 kg on one leg press is not 100 kg on another, be it at another gym or beside it. The app measures how two machines compare and carries weights over, or shows nothing when it cannot know. The code is [`gym_equivalence.dart`](../../tracker/lib/domain/services/gym_equivalence.dart); its doc comments have the exact limits.

## What converts

Only machines and cables, and never a timed exercise. Plates and dumbbells weigh the same everywhere.

When an exercise has variants, only machines of the same one do ([below](#variants)).

That goes by the exercise's equipment, not by how one machine loads: a plate-loaded machine converts, as its levers decide what its plates weigh. How it loads is only shown.

A **factor** is baseline kilograms per kilogram on that machine. At 0.9, 100 kg there counts as 90 kg on the baseline. The baseline is always 1.

**A factor belongs to one pair of machines.** There is no factor for a whole gym, because two machines of the same gym share no ratio. A machine that is not measured has no factor, and then nothing converts: no suggestion, no last time, no comparison. Showing the unconverted weight would be a confident wrong number.

A deleted gym is as unknown as an unmeasured one. So is a workout with no gym, once any gym is saved. That would drop everything logged before the first gym, so saving it asks whether past workouts were done there, and yes gives them that gym. Only the person can know, so nothing assumes it, and a restore or the sample data never asks. With no gym saved, only workouts without a gym compare: those of deleted gyms stay out, even after the last one is deleted. Weights are brought to the home gym, or to the first one should none be marked. A machine always compares with itself. `machineWeight` is the one place that decides this: ask it, never read a missing factor as 1.

## Several machines for one exercise

One exercise can have several machines, at one gym or at many. They are one exercise so that its history, PRs and plans stay together: a second exercise with the same name would split all of them. Most people never name one, and then each gym counts as having one machine without a name.

- **The first machine named at a gym does not take over the sets from before.** They were done on another one, so that one gets an entry too ("First machine", which can be renamed). Sets keep no machine; the entry says that it stands for them.
- **The baseline is the machine used most at the home gym**, one per variant, and not one the person has to choose. When another one overtakes it, every factor is measured again.
- **Which machine is said per set**, so one can be changed mid-workout. The next workout opens on the one used last at that gym.
- **Plans never name one.** Which machine is free is only known at the gym. What a plan can ask for is a variant.
- A machine that sets were logged on cannot be removed, as they would no longer say what they were done on.

## Variants

Two chest presses can move so differently, one angled and one converging, that a ratio between them says nothing. A **variant** is the person's own word for machines that feel like the same movement. It sits between the exercise and its machines.

- **Only the person decides what is one variant.** The test is whether they would notice the difference with their eyes closed. Brand and loading do not count, so the app never suggests one from them.
- **Nothing crosses two variants**: no suggestion, last time, PR, graph or conversion, not even a rough one. They share the exercise, its muscles and its place in a plan, and nothing else. Whoever wants two to compare puts them in the same variant.
- **An exercise has none until a second one is added.** All that was logged so far then becomes the first, so no number changes. Most exercises never need one and must look as if variants did not exist.
- **A set names a machine, never a variant.** The machine says which variant it is, so a wrong choice is corrected once and every set follows. A variant at a gym where no machine has a name is stood for by a machine without one, which the page calls by its gym.
- **At a gym where nobody said which variant it is, the app asks and guesses nothing.** Logging does not wait for the answer: the sets so far take the variant chosen later. Changing from a known variant is another matter, as the sets before it were done on the first one and stay there.
- **A plan can ask for a variant, or for any**, which is then the one used last at that gym. Asking for one at a gym where it was never done suggests no weight and says in words what was lifted elsewhere, until it is measured there.

## Another exercise of the same movement

The page that converts a weight also compares machines of different exercises, such as a chest press and an incline one. Two exercises share no strength curve, so this only answers "about how much do I put on": it says that it is rougher, is worked out for that page alone, and **never reaches a suggestion, a PR or a graph**.

## Only logged workouts give a factor

**Never ask the person for a ratio, and never word one as how a weight feels.** "100 kg here feels like 80 kg there" is a guess. Nobody can tell a machine's ratio by feel, and a field that asks for it turns the guess into a fact that then moves suggestions, graphs and PRs. There is no way to set or adjust a factor by hand, and no pulley setting either: a new feature must not bring one back.

The mechanics explain why machines differ, but they are not an input. A 2:1 pulley takes about half the force of a 1:1 one at the same stack weight, while cams, levers and friction follow no number the app could look up. Logged sets already contain all of it.

In the UI and in code, say what a weight converts to or counts as, and what it was estimated from.

## How it is estimated

Each workout on another machine is set against the estimated 1RM the person had **on the baseline on that day**, read from the workouts on it around that day. Getting stronger between two visits is then not mistaken for a lighter machine.

- The baseline's trend is only read between two workouts on it, never past the last one. A workout after it waits for the next one, so nothing assumes progress.
- When a workout used two machines only the first counts: the second was done tired.
- The factor is the recency-weighted median of those comparisons, so one odd day does not move it much.
- Sets above 15 effective reps are left out, as for every 1RM ([one-rep max](./08_one-rep-max.md)).
- A rated set counts the reps it had left, as for every 1RM, whatever the effective reps setting says. That setting only adjusts the sets still to log on a converted machine.

The range goes up to 5 to 1 either way round, because pulleys really do differ that much. A factor outside it is skipped by the estimate and left out of a backup.

## Another home gym

Every factor is measured against the home gym, so making another gym the home gym drops them all and estimates them again.

## When it is worked out again

`refreshGymFactors` reads **all** sessions, training blocks or not: a machine's ratio does not depend on how strong you are. Call it after anything that changes past workouts or how sets are read: a workout ends, a past one is saved or deleted, a restore, a machine added or removed or moved to another variant, a change to whether an exercise converts, another home gym. One workout on the baseline moves the trend every other machine is measured against, so all of them are worked out again.
