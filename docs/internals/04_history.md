# History

History keeps everything. It shows past workouts, brings one back and fixes a mistake in one. Deleting is never one tap away: a row has no swipe and no menu, and Delete workout is only in Edit workout's menu, behind a question.

## The first frame does not read the workouts

Opening History must cost the same with ten workouts as with a thousand. The first frame reads ids and start times only, into a [`WorkoutDateIndex`](../../tracker/lib/domain/services/workout_dates.dart) that works out months, counts and the streak when they are asked for. Rows have heights known from the text size, and the sessions behind them are read a page at a time as rows come into view.

So nothing on the page may need every session up front. Search does need them: it reads them when it opens. PRs are worked out for the whole app after the first frame ([`personal_records.dart`](../../tracker/lib/ui/core/ui/personal_records.dart)), and no page waits for them.

`history_first_open_device_test.dart` in `tracker/benchmark/` measures the first open.

## With a training block

The list shows the block, then a divider and a row that reveals the earlier workouts in place. The calendar and search follow what the list shows. Nothing is hidden for good.

## Editing a past workout

Edit workout works on a [`SessionDraft`](../../tracker/lib/domain/models/session_draft.dart) in memory. Nothing is written until Save, and leaving with changes asks.

- Each set of the draft remembers the saved set it came from. That is what makes it possible to say what changed, and to keep what the page does not edit (the id, the split day, when a set was logged).
- A stored weight stays untouched unless the shown value moved. Rounding 80 kg to pounds and back would otherwise change a set nobody edited.
- Values follow the same rules as in a workout, through the same shared functions.
- A finished workout is drawn in ink, never in blue: blue is a live workout.
- A draft is never written over a workout that changed or left History since it was made, on this tab or another: there is no merge. The one exception is the gym, for saving the first gym and its Undo: when nothing else changed, the draft keeps its edits. A gym the draft did not touch follows the stored one, even one picked from the sheet that asked the question, which Undo therefore takes off again. A gym the draft picked stays, unless the stored one became a different gym.

After a save or a delete, the gym factors are worked out again.
