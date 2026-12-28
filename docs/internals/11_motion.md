# Motion principles

How things move in the Tracker app. Motion here exists to show what changed
because of something the user did, never to decorate. The reference
implementation is the set row on the exercise page
(`tracker/lib/ui/workout/widgets/set_row_motion.dart`: `SetRowMotion` and the
render objects it moves; `exercise_page.dart`: `_setRow`, `_valueCell`,
`_followOpening`). The shared pieces live in
`tracker/lib/ui/core/ui/`: `motion.dart` (the M11 timings and the M12
switch), `row_motion.dart` (`RowMotion`, `followOpening`),
`animated_reveal.dart`, `animated_swap.dart` and `sliding_column.dart`.

Each principle names what goes wrong without it, so an audit can point at
the symptom.

## M1. One action, one motion

Everything that changes because of one action moves together, on one clock.
Nothing pops in or out while its neighbours glide: a label, an icon, a
tint, a border, the space under a list.

Without it: a row glides while its outline jumps, a button's label snaps
while the panel above it slides, a clock appears at full size in one frame.

## M2. Morph, don't swap

When an element changes state (folded to open, waiting to logged, compact
to expanded), interpolate one widget tree between its two looks: shared
parts move to their new place, parts only one look has fold or grow in.
Do not swap two different subtrees under an `AnimatedSize` or an
`AnimatedSwitcher`, which cuts the old look away in one frame and clips the
new one in as a curtain. Text fields and other stateful children keep their
`GlobalKey`s and their focus throughout.

Without it: the outline or the labels teleport, a field flickers or loses
its caret, the content is revealed top-down instead of growing.

## M3. Conserve space

When one thing gives up room while another takes it (one row folds as the
next opens, one tab's content shrinks as another grows), both run the same
duration and mirrored curves (`easeOutCubic` one way, `easeInCubic` on the
reverse of the same controller), so what one loses the other gains at every
frame and everything below them stays still. Do not delay one size change to
"stagger" it; stagger with opacity instead (M5).

Without it: rows under the change bob up and back down.

## M4. Never show empty room

A space never opens or closes empty. What fills it fades in with the room
(or slightly after it starts) and stays visible while the room closes;
`AnimatedReveal` keeps its last child while it leaves. Nothing collapses as
a hollow box under content that already changed.

Without it: a box grows with nothing in it for a few frames, or shrinks with
its content already gone.

## M5. Sequence with opacity, not with position

To read as "this closes, then that opens", fade the leaving parts out early
(the first ~30 % of the motion) and the arriving parts in late (the last
~60 %), while sizes and positions move together. Arriving labels may rise
the last few pixels into place.

Without it: either everything cross-dissolves at once into mush, or sizes
are staggered and break M3.

## M6. Leaving parts are gone for input

A part on its way out takes no taps and has no semantics
(`IgnorePointer` + `ExcludeSemantics`); a part on its way in takes taps as
soon as it is the target. Finders in tests still see an arriving part from
its first frame.

Without it: a tap lands on a fading button, a screen reader reads two
labels.

## M7. Don't animate what is being typed

Text that follows the user's input (a Log label that repeats the typed
weight, a running total) updates in place. It crossfades only when the step
it names changes and its words change with it (`AccentButton.labelKey`).
Identical text never crossfades with itself.

Without it: every keystroke shimmers, or the same label smears while it
crossfades with a copy of itself.

## M8. Keep the context, don't make the user redo the trigger

A flow that continues stays where it is: the keypad stays up when the next
set is due, a sheet stays open when its next step is in it. Avoid a motion
that undoes itself (a panel sliding down only to be called back up by the
next tap).

Without it: two motions and an extra tap for one intent.

## M9. Scroll with the motion, not after it

When something grows under an edge (the dock, the keypad, the keyboard, a
sheet's bottom), the page scrolls in the same frames as the growth, closing
the hidden part in step with it, and ends with the whole thing in view.

Without it: an item opens under the dock, then the page jumps or scrolls in
a second, separate motion.

## M10. Room follows what needs it

Padding or space reserved for an overlay (the keypad, a bar) opens at once,
so reveals can measure against it, and closes in step with the overlay
leaving, so a page scrolled to its end settles instead of jumping.

Without it: the list snaps down when the keypad goes, or a reveal scrolls
short because the room was not there yet.

## M11. Shared timing and curves

| Kind | Duration | Curve |
|---|---|---|
| The app fading from one theme to the other (`Motion.look`) | 200 ms | linear |
| Press feedback, label crossfade | 100 to 150 ms | `easeOutCubic` in, `easeInCubic` out |
| A state change in place (open, fold, tint, tick) | 220 ms | `easeOutCubic`, reverse `easeInCubic` |
| A panel sliding in and out (sheet, bar) | 240 ms in, 170 ms out | `easeOutCubic` in, `easeInCubic` out |
| The keypad sliding in and out | 240 ms in, 250 ms out | `easeOutCubic` in, `Motion.leave` out: seen all the way down |
| Room opening and closing (`AnimatedReveal`) | 320 ms in, 240 ms out | `easeOutCubic` |
| A try to read again (`Motion.attempt`), then failing | 900 ms at least, then 320 ms | `easeOutCubic` up, `easeInCubic` down |
| A PR filling its row (`Motion.record`) | 480 ms, starting 30 % in | `easeOutCubic`, reverse `easeInCubic` |

A failed read is over within a frame, which looks as if Retry did nothing. So
`LoadError` shows each retry for 900 ms before it says it failed, with a haptic.
Only a failure is held back: what a retry reads is shown as soon as it is there.
The first failure stands still, as nobody asked for a try yet.

A PR is the one motion made only to be watched: the row folds as any logged set
does, then fills from its start as the plan bar fills, each number turning as
the edge passes it. When a heavier set takes the PR over, one row drains as
the other fills. It only plays for a set lifted now, never as a page loads.

Two things that answer the same action share one row of this table.
`linear`, `bounce` and `elastic` curves are not used for UI state; what a
finger drags follows the finger instead (M14).

## M12. Reduced motion

Every animation checks `MediaQuery.disableAnimationsOf(context)` and jumps
to its end state when it is set: `Duration.zero` for implicit widgets,
`controller.value = target` for controllers. Scrolls jump instead of
animating.

## M13. Cheap frames

Animate with transitions (`FadeTransition`, `SizeTransition`,
`SlideTransition`) or with values read in a builder low in the tree. Never
rebuild the whole app or a whole page per frame (see `KeyboardReveal`),
never derive a theme from an animating value, and avoid an `Opacity` on a
large subtree that animates for long. A change of theme fades a picture of the
old look out over the new one (`LookFade`). Where text fields or many labels
move, lay them out once and let a render object read the animation and place,
clip and fade them (`set_row_motion.dart`). What an action changes away from
the finger can be built in the frames after it, one part a frame.

## M14. What the finger drags follows it

A page swiped back (iOS: `custom_route.dart`, from the leading edge or from
anywhere on the page) stays under the finger, 1:1, with no curve, and what
it uncovers comes through as soon as it moves. On release a quick flick or
a page past halfway leaves, anything less settles back, both on a spring
that starts at the finger's speed (`AnimationController.fling`), never from
rest on a fixed curve. Where letting go would lose something (a `PopScope`
that refuses), the page gives way less and less, then settles back and
asks. Sideways drags on the page (a chart scrub, the keypad's ruler, a
segmented control's slide, a text
field's caret, an open swipe-to-delete row) keep their swipes; the leading
edge always goes back.

The keypad (`slide_up_panel.dart`) drags down from anywhere on it. Let go past
a third of its height, or flicked, it keeps the finger's speed until it is off
the screen, never slower than 1800 px/s: a slower one picks up to that within
a few frames. Anything less settles back. The keypad's stepper keeps its
drags.

The keypad stepper's handle (`number_keypad.dart`) cannot go as far as the
finger, so it leans its way inside the block while the track behind it runs
1:1 with the finger; let go, it eases back to the middle (220 ms).

The bottom bar's glow (`tab_glow.dart`) follows a drag across the tabs the
same way, resting on each tab a little before it slips to the next, also once
the finger has left the bar. Let go, it settles on the picked tab on a spring
from its own speed, then shrinks into the icon (240 ms).

A notice (`notice_strip.dart`) is dragged to either side or down. Let go past
a third of its size, or flicked, it fades out the way it was going at the
finger's speed, and its room closes behind it. Anything less settles back.

A row being reordered (`reorder_list.dart`) stays under the finger the same
way. Near the top or bottom of the page it scrolls the page under it: the
speed follows how deep the finger is in the edge zone, eases in and out, and
slows down ahead of the list's end. A row lifted there scrolls nothing until
the finger moves toward the edge.

Where a row can also be dropped on another one (a split day's exercises, to
make a superset), it joins only after 150 ms over the other one's middle, which
then shows it ("Superset" on its edge). On its way past, the row joins nothing.
Dropped, the two cards become one: every exercise slides from where it was on
the screen, the one in the hand from where it was let go (`slide_scope.dart`,
320 ms), whichever card it ends up in.

Without it: the page lags or leads the finger, jumps when it is let go, or a
swipe meant for a row or a chart closes the page.
