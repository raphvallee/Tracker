# Splits, sharing and backup

The Splits tab plans only. It has no button that starts a workout.

## Drafts

Every edit lands at once in a draft ([`SplitDraftsCubit`](../../tracker/lib/ui/splits/view_models/split_drafts_cubit.dart)) that survives a restart. The saved split changes only on Save, which writes the whole split. An edit that brings the draft back to its base removes the draft, so there is never an unsaved mark over nothing.

- Every edit can be undone, back to the saved split. What was typed in one go in a field is undone in one go. The history itself is not saved, so after a restart only new edits can be undone.
- The Splits page undoes the split's edits in order. A day's page undoes only that day's, and keeps what was done to other days since: a page never takes back something it does not show.
- Days and rows remember their place in the saved split (`origin`) and whether they were dragged. [`split_diff.dart`](../../tracker/lib/domain/services/split_diff.dart) needs both to name the row that was moved, and not the neighbor it passed.
- Every change the diff can find is worded for people, since the review sheet lists it before Save. A new field of a plan needs a line there, or it is saved without being shown.

## Sharing a split

Splits go from phone to phone without a server: as a `.tracksplit` file, a QR code, or text in a chat message. All three carry the same JSON ([`split_share.dart`](../../tracker/lib/domain/services/split_share.dart)).

- **Only the plan travels.** Names, days, exercises, targets, rest times and instructions. Weights, workouts and gyms never do, and neither does the [variant](./06_gym-factors.md#variants) a row asks for: it is the sender's own word for machines the friend may not have.
- **Exercises travel by name**, not by id, and are matched by name and kind (timed or counted) in the other library. Missing ones are created, numbered when the name belongs to the other kind. Names are compared without what does not show (joiners, direction marks, tags), which a name keeps for emoji and scripts: with one in it, a stranger's "Bench press" would be a second exercise that reads like the first. The Greek and Cyrillic letters drawn like a Latin one are taken for it too. A letter that is only close, or of another alphabet, still makes a second exercise: telling those apart takes Unicode's table of confusables, which the app does not carry.
- **The format has a version**, the digit in `TRK2.`. Older ones must stay readable: a code in someone's chat does not update. A newer one is refused with words that say to update the app.
- **What can be made can be shared.** The editor, sharing and backup take their sizes from [`plan_limits.dart`](../../tracker/lib/domain/models/plan_limits.dart). A limit checked in only one of them makes splits that are sent and cannot be read. The one exception: a share is also held to 2 MB of JSON and to a total of splits, days and sets, the sets of one day included, which only a plan far past any real one reaches, and the sheet says so instead of sending it. The totals are there because pages build all they show: the Splits page every split and day, a superset's page every set. A code small enough for a chat message could hold enough of them to freeze the app for half a minute.
- **What comes in is not trusted.** Payloads are size-capped, inflating included, and an unreadable one says why in plain words. One limit, on the plan's JSON without layout, decides for the file, the code and the sender, so no way of sharing takes a plan another refuses. The platform sides only stop reading far past it and leave the verdict to Dart. The size is counted on the text before anything reads it, since reading is what costs. So are its nesting, its lists and objects, and the names in one object: 1 MB of names chosen to share a hash took half a minute to read, and 2 MB of empty objects a second.
- **Text from a file goes through `wellFormed`.** JSON can spell half of a character. Isar stores it and then fails to read it, and with it every split and exercise, after a restart too: one import would lose the library. This holds for a backup as well.
- **Flutter's own deep links stay off** (`AndroidManifest.xml`, `Info.plist`). The platform sides take the links. Flutter would open one as a page too, and `trackersplit:/`, which any web page can link to, is the page `/`: a second copy of the app over the first.
- **A length in characters bounds nothing by itself.** One letter can carry 650,000 accents, count as one character, fit in a QR code and freeze every page that shows it. Eleven emoji joined into one count as one too, and are drawn as eleven where no font has the joined one. `clipText` and `TextLimitFormatter` also cap the size of each character and how much of a text is drawn side by side; a limited text or field goes through them.
- **A share is never refused for a missing or unknown muscle.** A matched exercise needs none, and a new one that nothing can give one is listed as such in the library, where its editor asks for one. Refusing would punish the friend for something the sender cannot see.
- **Nothing is written until Import**, and then in one transaction.
- **A share always adds a new split**, numbered when its name is taken. Only a backup's Add skips a split that is already there.
- A link longer than a QR code holds greys the code out and says so. File and text still work.

On iOS and Android the platform side keeps an opened file or link until Dart takes it, so one that launched the app is not lost. Dart reads them one at a time.

**There is one copy of the app.** Two would each save their own running workout over the other's, and sets would be lost. So on Android no other app starts the app itself to open a split: it starts [`OpenSplitActivity`](../../tracker/android/app/src/main/kotlin/me/raph/tracker/OpenSplitActivity.kt), which passes only the address on. A new way in from other apps goes through it too. The home screen still has to start [`MainActivity`](../../tracker/android/app/src/main/kotlin/me/raph/tracker/MainActivity.kt), so any app can: it drops what comes with the intent, and a copy that Android makes of it for an app waiting for a result runs nothing and opens the real one. `singleTask` in the manifest does not prevent that copy.

## Backup

The export is a zip of `backup.json` (everything, ids kept), `sets.csv` (a row per set, for spreadsheets) and `backup.schema.json` (for reading the JSON in any language). The code is in [`backup.dart`](../../tracker/lib/domain/services/backup.dart) and [`data_transfer.dart`](../../tracker/lib/data/services/data_transfer.dart).

- **Replace** puts back everything with its ids, settings included, and drops split drafts, which may point at splits that are gone. It asks first, and is refused while a workout runs.
- **Add** gives new records fresh ids with every reference remapped, and leaves settings as they are. It is refused while a workout runs, which it could not see.
- **Add has no identity to match by**, so it goes by what records say and keeps them apart when that is unclear: a duplicate can be deleted, two gyms' mixed workouts cannot be told apart again. The one exception is the only gym of a name on each side, which is taken for the same unless both are described and differently: a new phone's home gym must take the old phone's workouts. A matched gym takes only what it has nothing for here, so a setup note or unavailable mark removed here can come back from a backup. The rules are on `planBackupMerge`; whatever they become, adding the same backup twice must add nothing the second time.
- **A file is read and checked whole before anything changes** (`Backup.fromJson`), so nothing after that may refuse it. A value no editor takes is brought into range, so no logged set is lost over it; what cannot be understood (another format version, a newer settings version, an unknown set type, two records under one id) refuses the file.
- A backup always holds everything, whatever training block is in view.

A new stored field that is missing here is silently lost on the next restore. Add it to `backup.json` and its schema, and to `sets.csv` when it is about a set.
