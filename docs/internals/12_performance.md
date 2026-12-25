# Performance

The worst UI frame of a typical action should take **4 ms or less**. That is a target, not a gate: when a page cannot get there without looking or behaving differently, say so instead of working around it.

[Measuring frame times](../operations/02_frame-times.md) has the procedure, and the [frame audit](../operations/03_frame-audit.md) the last numbers of every page and animation. Only numbers from one run of the script can be compared.

## What makes frames long here

Each of these was measured. Most come from one fact: tabs, and pages under other pages, stay mounted and keep building.

### Building what nobody sees

- **A page in a hidden tab, or under another page, builds with every edit of what it shows.** `BuildsWhenSeen` and `WhenSeen` make it wait until everything stands still or it is shown. `HeldLook` does the same for a new theme or display setting. A `Theme` of its own does not shield a page: the Cupertino theme and the selection style above it still reach it, so `HeldLook` holds those too.
- **A page that listens to a whole cubit builds on every change of it.** Select what it shows. A setting that is a list is another list after every change, so compare its values.
- **Reading `MediaQuery` high in the tree** builds the page on every frame of the keyboard, and so does a callback that calls `MediaQuery.of`. Use the widgets of `keyboard_inset.dart`, and `mediaNow` in callbacks. Nothing may rebuild the app per keyboard frame, such as a theme made from the inset.

### Building everything for one change

- **An edit changes one card and the page builds them all.** `KeptParts` gives back what was built last time while nothing it was built from changed. List everything the part shows and every value its callbacks hold, or it goes stale.
- **What follows a finger is not `setState`.** Let only the thing in the hand listen to a `ValueNotifier`.
- **A field's `onChange` also fires when only its caret moved.** Call `setState` only when the text changed.
- **`SliverLayoutBuilder` builds its sliver on every frame of a scroll.**
- **What a search hides can stay built.** Taken down by the first letter, it is built again when the last one is deleted.

### Building it all in one frame

- **A page is off the screen in its first frame** (`OpeningFrames`), so a page that is a list is built over two. A page that is one big widget asks `OpeningFrames.isFirst` and builds itself in steps, or wraps parts in `LaterFrame`, which keeps their room free.
- **A list replaced at once**, by a letter typed or a tap, builds the rows in view first with `SteppedRows`.
- **What a tap changes away from the finger can come in the frames after it**, one part a frame.
- **Data that arrives while a page opens can undo all of this.** Build what it brings in steps too.
- **What a crossfade brings in is unseen for its first 88 ms** (`AnimatedSwap`), long enough to spread it with `LaterFrame`.
- **`OpeningFrames.isFirst` is also true in a hidden tab before it is first opened**, so its parts are spread there too.
- **Work that needs no widget can start before the page.** The share sheet has the QR code worked out in an isolate from the moment it opens.
- **The first text in a font is expensive.** `warmUpLaunch` pays for it while the files open.

### Laying out again on every frame

- **Rows that change size are laid out once.** Render objects read the animation and move, clip and fade the parts ([`set_row_motion.dart`](../../tracker/lib/ui/workout/widgets/set_row_motion.dart)).
- **An outline that gets thicker lays out everything inside it.** Keep the inside's width fixed.
- **A theme that changes color by color builds the whole app on each frame.** `LookFade` takes the new one at once, under a picture of the old one that fades out.
- **A sheet without a layer of its own is painted again on every frame it moves.** `SheetSurface` has one.

### Moving elements by accident

- **`AnimatedSwitcher` with a `layoutBuilder` that wraps only the page left** moves that page in the tree and builds it again. Wrap both the same way.
- **What two states show at the same place in a `Column` shares one element**, and one takes over the other's animation. Give them keys.

## What not to add

- Nothing that repaints without end.
- No `Opacity` on a large subtree that animates for long.
- Nothing in History's first frame that grows with the number of workouts ([history](./04_history.md#the-first-frame-does-not-read-the-workouts)).
