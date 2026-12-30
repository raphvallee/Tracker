# Architecture

Tracker is one Flutter app with a local database. There is no server: everything below runs on the device.

```mermaid
flowchart TD
  main["main.dart<br/>opens the database, builds the session"] --> routing
  routing["routing<br/>AppSession, the five-tab shell"] --> ui
  ui["ui/&lt;feature&gt;<br/>widgets and cubits"] --> core["ui/core<br/>shared widgets, themes"]
  ui --> data
  core --> data["data<br/>repositories and services"]
  ui --> domain
  data --> domain["domain<br/>models and pure logic"]
  data --> isar[("Isar database")]
  ui --> hydrated[("Hydrated JSON")]
```

## Layers

- **Domain (`lib/domain`)** knows nothing of the rest of the app. `models` are what is stored and the value types around it; Isar's annotations are the only outside dependency. `services` are pure functions over them: no database, no `BuildContext`. Any rule about training belongs here, because here it can be tested in milliseconds.
- **Data (`lib/data`)** is the only place that touches Isar. One repository per collection, reached through [`TrackerRepository`](../../tracker/lib/data/repositories/tracker_repository.dart). That boundary is also the way out if Isar has to go ([ADR 0001](../adr/0001-isar-community.md)), so no Isar type may leak above it. `services` are what works on the whole database or on files: seeding, backup, sample data.
- **UI (`lib/ui`)** is grouped by feature. A cubit in `view_models` is a view model in the sense of the case study: it holds what outlives a page. A page that only reads and shows data needs none, it reads the repository itself.
- **Core (`lib/ui/core`)** holds what several features use. It knows one feature's view model, `SettingsCubit`, since settings decide how values are shown everywhere.
- **Routing (`lib/routing`)** is the shell. Features depend on `tab_navigation.dart` to change tab, never on the shell itself.

Features may open each other's pages. When two of them need the same piece, it moves to `ui/core/ui`.

Use `package:` imports across folders. Material widgets come from `package:material_ui/material_ui.dart` and Cupertino ones from `package:cupertino_ui/cupertino_ui.dart`: Flutter deprecated the copies inside the framework. The base look is Forui, and [`material_theme_bridge.dart`](../../tracker/lib/ui/core/themes/material_theme_bridge.dart) gives Material widgets the same theme.

## Startup

[`main.dart`](../../tracker/lib/main.dart) is the composition root. It opens the saved state and the database, then runs [`AppSession`](../../tracker/lib/routing/app_session.dart), which provides the repository and the three app-wide cubits.

- The exercise library is seeded after the first frame, so a slow write cannot delay the launch and a failed one cannot prevent it.
- **A device without any room cannot open the app.** The database itself needs about 2 MB to open, so reading the saved state without its lock file does not help. The room is looked at before anything is opened: the look fills what is left for a moment, and a save at that time would fail.
- Test mode swaps the whole session (repository, cubits and their storage) under a new key instead of clearing it. Nothing of the sample data can then leak into the real data, or the other way around.
- On the first open the welcome guide lies over the shell, not in its place: the tab it leads to is whole when it leaves. A shared split that opened the app waits for the guide, as its page would open underneath. A full device and test mode show no guide.
- The first screen is built over a few frames behind the launch screen. Hidden tabs are built one at a time shortly after, so opening one is instant.

## The shell

Five tabs (Feed, History, Workout, Splits, Exercises), each with its own navigator. Tabs and the pages pushed in them **stay mounted** when another one is shown. Two rules follow from that:

- A page must notice when the data it read has changed ([keeping pages fresh](./02_state-and-persistence.md#keeping-pages-fresh)).
- A page nobody sees must not cost frames ([performance](./12_performance.md)).

The shell does not resize for the phone's keyboard, it lies over the app. A page with text fields makes its own room with the widgets of [`keyboard_inset.dart`](../../tracker/lib/ui/core/ui/keyboard_inset.dart).

## Where state lives

| State | Lives in | Survives a restart |
| --- | --- | --- |
| Exercises, gyms, splits, past workouts | Isar, through the repositories | yes |
| The running workout, settings, unsaved split edits | hydrated cubits | yes |
| Edits to a past workout | the page's `SessionDraft` | no, and leaving asks first |
| Undo of split edits, a discarded workout | memory | no |

[State and persistence](./02_state-and-persistence.md) has the rules for each.

## Errors

Every uncaught error goes through [`AppLog`](../../tracker/lib/data/services/app_log.dart), which mirrors to `tracker.log` in the app's documents folder. A read that fails is shown in place with `LoadError` and its Retry button. A write that fails keeps what the person did and says so: a workout that could not be saved stays the running one.
