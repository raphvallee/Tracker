# Graphs

Every graph follows one exercise. A best weight or 1RM over all exercises would mix lifts that have nothing to do with each other, so there is none; volume adds up, so Progression also shows it for every exercise together. What a graph plots is worked out in [`graph_series.dart`](../../tracker/lib/domain/services/graph_series.dart), without widgets.

| Measure | Drawn as | Why |
| --- | --- | --- |
| Estimated 1RM | a line, a point per session | It moves both ways. |
| 1RM PR | a staircase over faint sessions | It only climbs, and the step is the news. |
| Heaviest weight | a line | The most weight, in home gym weight, whatever the reps. |
| Volume | columns per week or month | One session says little about volume. |
| Longest hold | a line | A timed exercise's only measure. |

- **A set that says too little is left out, never shortened.** Above 15 effective reps there is no 1RM and no point, while heaviest weight and volume still count the set. The evidence is in [one-rep max](./08_one-rep-max.md). An assisted (negative) weight has a [1RM of its own](./08_one-rep-max.md#assisted-weights) but no volume, and an exercise only ever done with help does not offer volume at all. A graph with nothing to plot says which it is: no estimate possible, or not comparable with the home gym.
- **Ranges count back from today**, not from the last session. After a break the graph shows the break.
- **All graphs share one range and one scope**, so two of them can be compared at a glance.
- **Empty weeks and months are shown** as empty columns, but an average only counts the ones trained in.
- **Machine and cable weights count as on the baseline machine at the home gym** ([gym factors](./06_gym-factors.md)). A set that cannot be brought there is left out, while its workout still counts as done. Everything else counts as logged.
- **A graph follows one variant** of an exercise that has several, and names it. Without a choice it is the one done most.
- **A workout's "lifted" total is as logged**, in the Feed, History and the finish sheet: it says what was moved that day. A volume graph compares days, so it counts home kilograms and can differ.
- With a training block a graph carries two readings, the block's and every workout's. The setting says which one leads.

`AnalyticsData` reads sessions, exercises and gyms once for all graphs of a page. A new graph asks it for a series instead of reading again.

Graphs are drawn in ink by our own painter ([`graph_chart.dart`](../../tracker/lib/ui/core/ui/graph_chart.dart)), not by a chart package. Changing the range slides the same data like a camera ([motion](./11_motion.md)), which needs both ranges laid out at once.
