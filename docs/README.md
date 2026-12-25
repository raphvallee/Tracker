# Documentation

New here? Read [the glossary](./internals/00_glossary.md) and [the architecture](./internals/01_architecture.md), then the doc of the area you work on. To get the app running, follow [Development](./operations/00_development.md).

## Internals

Why things are the way they are: decisions, constraints that span files, and traps. The numbers give a reading order.

| Doc | Answers |
| --- | --- |
| [00 Glossary](./internals/00_glossary.md) | What does this word mean in the code and in the app? |
| [01 Architecture](./internals/01_architecture.md) | Which layer does this belong to, and what may it depend on? |
| [02 State and persistence](./internals/02_state-and-persistence.md) | Where is this stored, and how does a page notice a change? |
| [03 Workout](./internals/03_workout.md) | How does a running workout behave, and what may never be lost? |
| [04 History](./internals/04_history.md) | How are past workouts edited, deleted and restored? |
| [05 Splits and sharing](./internals/05_splits-and-sharing.md) | How do drafts, shared splits and backups work? |
| [06 Machine weights across gyms](./internals/06_gym-factors.md) | When does a weight convert to another gym, and when not? |
| [07 Training blocks](./internals/07_training-blocks.md) | What does a new block hide, and what still reads everything? |
| [08 One-rep max](./internals/08_one-rep-max.md) | Which formula, for which sets, on what evidence? |
| [09 Analytics](./internals/09_analytics.md) | What does each graph count? |
| [10 UI](./internals/10_ui.md) | Which shared widget, color or wording do I use? |
| [11 Motion](./internals/11_motion.md) | How should this move? |
| [12 Performance](./internals/12_performance.md) | Why is this frame long? |
| [13 Testing](./internals/13_testing.md) | Does this need a test, and where does it go? |
| [14 Isar tests on CI](./internals/14_isar-tests.md) | Why does this test hang only on CI? |

## Operations

Procedures that work, step by step.

| Runbook | Use it to |
| --- | --- |
| [00 Development](./operations/00_development.md) | Set up, run, check and commit |
| [01 Screenshots and video](./operations/01_screenshots-and-video.md) | Capture any page or flow |
| [02 Frame times](./operations/02_frame-times.md) | Measure whether a change makes frames longer |
| [03 Frame audit](./operations/03_frame-audit.md) | Look up the last measured frame time of a page |
| [04 iPhone from Windows](./operations/04_iphone-from-windows.md) | Install the app on an iPhone without a Mac |
| [05 Releases](./operations/05_release.md) | Create and publish a GitHub release |

## Decision records

- [0001 Stay on isar_community through v1.0](./adr/0001-isar-community.md)

## Writing docs

The rules are in [AGENTS.md](../AGENTS.md#documentation). In short: write down what the code cannot show, link to the source instead of copying it, and rewrite a decision that changed instead of adding a second one.
