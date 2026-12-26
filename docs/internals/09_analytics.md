# Graphs

Every graph follows one exercise. A line over all exercises would mix lifts that have nothing to do with each other, so there is none. What a graph plots is worked out in [`graph_series.dart`](../../tracker/lib/domain/services/graph_series.dart), without widgets.

| Measure | Drawn as | Why |
| --- | --- | --- |
| Estimated 1RM | a line, a point per session | It moves both ways. |
| 1RM PR | a staircase over faint sessions | It only climbs, and the step is the news. |
| Heaviest weight | a line | As logged, whatever the reps. |
| Volume | columns per week or month | One session says little about volume. |
| Longest hold | a line | A timed exercise's only measure. |

- **A set that says too little is left out, never shortened.** Above 15 effective reps there is no 1RM and no point, while heaviest weight and volume still count the set. The evidence is in [one-rep max](./08_one-rep-max.md). An assisted (negative) weight likewise has no 1RM and no volume, only heaviest weight.
- **Ranges count back from today**, not from the last session. After a break the graph shows the break.
- **All graphs share one range and one scope**, so two of them can be compared at a glance.
- **Empty weeks and months are shown** as empty columns, but an average only counts the ones trained in.
- **Weights at other gyms come home by their factor** when the machine is measured ([gym factors](./06_gym-factors.md)). Everything else counts as logged.
- With a training block a graph carries two readings, the block's and every workout's. The setting says which one leads.

`AnalyticsData` reads sessions, exercises and gyms once for all graphs of a page. A new graph asks it for a series instead of reading again.

Graphs are drawn in ink by our own painter ([`graph_chart.dart`](../../tracker/lib/ui/core/ui/graph_chart.dart)), not by a chart package. Changing the range slides the same data like a camera ([motion](./11_motion.md)), which needs both ranges laid out at once.
