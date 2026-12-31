import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/exercise_machines.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/domain/services/split_diff.dart';
import 'package:tracker/domain/services/split_rotation.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/app_menu.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/new_day.dart';
import 'package:tracker/ui/core/ui/opening_frames.dart';
import 'package:tracker/ui/core/ui/peek.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/reorder_list.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/sliding_column.dart';
import 'package:tracker/ui/core/ui/swipe_to_delete.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/training_block_scope.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/core/ui/when_seen.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/widgets/start_workout.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

import 'draft_marks.dart';
import 'new_split_sheet.dart';
import 'review_changes_sheet.dart';
import 'share_split_sheet.dart';
import 'split_day_editor_page.dart';

/// The Splits tab: plans only, edited in place. Every edit lands in a draft
/// that survives the app closing; nothing here starts a workout.
class SplitsPage extends StatefulWidget {
  const SplitsPage({super.key});

  @override
  State<SplitsPage> createState() => _SplitsPageState();
}

class _SplitsPageState extends State<SplitsPage>
    with SingleTickerProviderStateMixin, BuildsWhenSeen, NewDay {
  final List<StreamSubscription<Object?>> _subscriptions = [];

  /// Space past the last split, made while a menu needs it to scroll clear
  /// of the bottom bar.
  late final AnimationController _room = AnimationController.unbounded(
    vsync: this,
  );

  /// Each split menu's last row, by split id: measured when the menu opens.
  final Map<int, GlobalKey> _menuEnds = {};

  /// The room's box: its top is where the splits end.
  final GlobalKey _roomKey = GlobalKey(debugLabel: 'splits room');

  /// The splits have been on screen: rows that show up from now on (a
  /// removed day's) grow in instead of being there.
  bool _shown = false;
  List<WorkoutSplit>? _splits;

  /// Null until first loaded: they order the list, which would otherwise
  /// slide into place on every open.
  List<SplitDayVisit>? _visits;
  bool _visitsFailed = false;
  StreamSubscription<List<WorkoutSplit>>? _splitsSubscription;
  bool _splitsFailed = false;

  /// Numbers the visit reads: only the newest one is shown.
  int _visitReads = 0;
  Map<int, String> _names = const {};
  Set<int> _timed = const {};
  Map<(int, int), String> _variants = const {};
  bool _didLoad = false;

  /// The splits as last built: an edit builds only the one it changed.
  final _sections = KeptParts();

  /// The split on top, for what is pressed on the page.
  late int _currentId;

  /// "Trained today" is worded for the day it is built on.
  @override
  void onNewDay() => setWhenSeen();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) {
      _splits = const [];
      _visits = const [];
      return;
    }
    unawaited(_watchSplits(repo));
    _subscriptions
      ..add(
        repo.exercises.watchAll().listen(
          (exercises) => setWhenSeen(() {
            _names = {
              for (final exercise in exercises) exercise.id: exercise.title,
            };
            _timed = {
              for (final exercise in exercises)
                if (exercise.timed) exercise.id,
            };
            _variants = variantNamesOf(exercises);
          }),
        ),
      )
      ..add(repo.sessions.watchChanges().listen((_) => _loadVisits()));
    // A new (or undone) block reorders by what was trained in it.
    if (SettingsCubit.maybeOf(context) case final settings?) {
      _subscriptions.add(
        settings
            .changesOf((state) => state.blockStart)
            .listen((_) => _loadVisits()),
      );
    }
    _loadVisits();
  }

  /// Done once the first read has worked or failed.
  Future<void> _watchSplits(TrackerRepository repo) {
    final first = Completer<void>();
    void answered() {
      if (!first.isCompleted) first.complete();
    }

    unawaited(_splitsSubscription?.cancel());
    _splitsSubscription = repo.splits.watchAll().listen(
      (splits) {
        setWhenSeen(() {
          _splits = [...splits]..sort((a, b) => a.order.compareTo(b.order));
          _splitsFailed = false;
        });
        answered();
      },
      onError: (Object error, StackTrace stackTrace) {
        AppLog.error('splits', error, stackTrace);
        if (mounted) setWhenSeen(() => _splitsFailed = true);
        answered();
      },
    );
    return first.future;
  }

  Future<void> _retry() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    await (_watchSplits(repo), _loadVisits()).wait;
  }

  Future<void> _loadVisits() async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) return;
    final blockStart = blockStartOf(context);
    final sessionsRepo = blockStart == null
        ? repo.sessions
        : repo.sessions.since(blockStart);
    final read = ++_visitReads;
    try {
      final visits = await sessionsRepo.getSplitVisits();
      if (!mounted || read != _visitReads) return;
      setWhenSeen(() {
        _visits = visits;
        _visitsFailed = false;
      });
    } catch (error, stackTrace) {
      AppLog.error('split-visits', error, stackTrace);
      if (!mounted || read != _visitReads) return;
      setWhenSeen(() => _visitsFailed = true);
    }
  }

  @override
  void dispose() {
    unawaited(_splitsSubscription?.cancel());
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _room.dispose();
    super.dispose();
  }

  /// A split's menu opens below its button and the page knows nothing of it:
  /// once it has grown in (the menu reports shown after its entrance), scroll
  /// the page up until its last row clears the bottom of the list, making
  /// room past the last split when that is short.
  void _revealMenu(BuildContext section, GlobalKey menuEnd) {
    // Measured once this frame lays the menu out at full size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !section.mounted) return;
      final scrollable = Scrollable.maybeOf(section);
      final viewport = scrollable?.context.findRenderObject();
      final row = _tileBox(menuEnd.currentContext);
      if (scrollable == null || viewport is! RenderBox || row == null) return;
      final menuBottom =
          row.localToGlobal(Offset(0, row.size.height)).dy + _menuMargin;
      final visibleBottom = viewport
          .localToGlobal(Offset(0, viewport.size.height))
          .dy;
      final overflow = menuBottom - visibleBottom;
      if (overflow <= 0) return;
      final position = scrollable.position;
      final target = position.pixels + overflow;
      void scroll() {
        if (!mounted || !position.hasPixels) return;
        final to = target.clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
        Motion.reduced(context)
            ? position.jumpTo(to)
            : position.animateTo(
                to,
                duration: Motion.state,
                curve: Motion.enter,
              );
      }

      if (target <= position.maxScrollExtent) return scroll();
      // Enough room for the end of the splits to scroll [overflow] up and
      // still reach the bottom of the list. Measured from where they end:
      // splits that fill less than a screen leave a gap no scroll can use.
      final room = _roomKey.currentContext?.findRenderObject();
      if (room is! RenderBox || !room.hasSize) return;
      final splitsEnd = room.localToGlobal(Offset.zero).dy;
      _room.value = math.max(_room.value, visibleBottom + overflow - splitsEnd);
      // The room lays out with the next frame: scroll after it.
      WidgetsBinding.instance.addPostFrameCallback((_) => scroll());
    });
  }

  /// The menu closed: let the room it made shrink away.
  void _releaseRoom() {
    if (_room.value <= 0) return;
    Motion.reduced(context)
        ? _room.value = 0
        : _room.animateTo(0, duration: Motion.roomOut, curve: Motion.enter);
  }

  /// Below the menu's last row: its group's padding and some air.
  static const _menuMargin = 16.0;

  static RenderBox? _tileBox(BuildContext? context) {
    RenderBox? box;
    context?.visitAncestorElements((element) {
      if (element.widget is! FTile) return true;
      final object = element.findRenderObject();
      if (object is RenderBox && object.hasSize) box = object;
      return false;
    });
    return box;
  }

  @override
  Widget build(BuildContext context) {
    final splits = _splits;
    final visits = _visits;
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(
          context,
          title: 'Splits',
          actions: [.text('New', onPress: () => showNewSplitSheet(context))],
        ),
        SliverToBoxAdapter(
          child: MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              child:
                  (_splitsFailed && splits == null) ||
                      (_visitsFailed && visits == null)
                  ? LoadError(what: 'your splits', onRetry: _retry)
                  : splits == null || visits == null
                  ? const SizedBox.shrink()
                  : splits.isEmpty
                  ? const _NoSplits()
                  : _withSettings(
                      (settings) =>
                          // Keeps what it shows under a day's editor: the
                          // frames of an edit are that page's.
                          WhenSeen<
                            SplitDraftsCubit,
                            SplitDraftsState,
                            SplitDraftsState
                          >(
                            select: (drafts) => drafts,
                            builder: (context, drafts) {
                              if (!_shown) {
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => _shown = true,
                                );
                              }
                              final ordered = splitsByLastUsed(
                                splits,
                                visits,
                                currentSplitId: settings?.currentSplitId,
                                usedAt: settings?.splitsUsedAt ?? const {},
                              );
                              final lastTrained = lastTrainedBySplit(visits);
                              _currentId = ordered.first.id;
                              // The current split leads; switching slides the
                              // new one up and the old one right below it.
                              return SlidingColumn(
                                children: <Widget>[
                                  for (final (i, split) in ordered.indexed)
                                    // A split a frame while the tab is hidden.
                                    LaterFrame(
                                      key: ValueKey('split-${split.id}'),
                                      frames: 2 * i,
                                      // More than anyone plans, all in one
                                      // frame, would freeze the app.
                                      arriving: !_shown && i >= maxSharedSplits,
                                      child: _section(
                                        split,
                                        drafts.entries[split.id],
                                        isCurrent: split.id == _currentId,
                                        lastTrained: lastTrained[split.id],
                                        lastDone: lastDoneByDay(split, visits),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                    ),
            ),
          ),
        ),
        // Room to scroll a name being typed above the keyboard.
        const KeyboardRoom(onlyWhileUp: true),
        SliverToBoxAdapter(
          child: AnimatedBuilder(
            animation: _room,
            builder: (context, _) =>
                SizedBox(key: _roomKey, height: _room.value),
          ),
        ),
      ],
    );
  }

  /// [split]'s part of the page, built again only when something it shows
  /// changed. Whether it was [_shown] only matters to rows that arrive, which
  /// comes with a change of its own.
  Widget _section(
    WorkoutSplit split,
    SplitDraftEntry? entry, {
    required bool isCurrent,
    required DateTime? lastTrained,
    required Map<int, DateTime> lastDone,
  }) {
    final trained = lastTrained == null
        ? 'not trained yet'
        : 'trained ${agoLabel(lastTrained)}';
    return _sections.part(
      split.id,
      [
        split,
        entry,
        isCurrent,
        trained,
        _names,
        _timed,
        _variants,
        for (final day in split.splitDays) lastDone[day.id],
      ],
      () => _SplitSection(
        split: split,
        entry: entry,
        isCurrent: isCurrent,
        currentId: () => _currentId,
        takenNames: () => {
          for (final other in _splits ?? const <WorkoutSplit>[])
            if (other.id != split.id) normalizedName(other.title),
        },
        trained: trained,
        lastDone: lastDone,
        names: _names,
        timed: _timed,
        variants: _variants,
        menuEnd: _menuEnds.putIfAbsent(split.id, GlobalKey.new),
        onMenuShown: _revealMenu,
        onMenuHidden: _releaseRoom,
        arriving: _shown,
      ),
    );
  }

  Widget _withSettings(Widget Function(SettingsState? settings) builder) {
    if (SettingsCubit.maybeOf(context) == null) return builder(null);
    return BlocBuilder<SettingsCubit, SettingsState>(
      buildWhen: (a, b) =>
          a.currentSplitId != b.currentSplitId ||
          !mapEquals(a.splitsUsedAt, b.splitsUsedAt),
      builder: (context, settings) => builder(settings),
    );
  }
}

class _NoSplits extends StatelessWidget {
  const _NoSplits();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'No splits yet',
            style: theme.typography.body.md.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'A split is your training plan, broken into days like Push, '
            'Pull and Legs. Start one from a template or from scratch.',
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            prefix: FLucideIcons.plus,
            label: 'New split',
            onPress: () => showNewSplitSheet(context),
          ),
        ],
      ),
    );
  }
}

enum _SplitAction { makeCurrent, duplicate, share, delete }

class _SplitSection extends StatefulWidget {
  const _SplitSection({
    required this.split,
    required this.entry,
    required this.isCurrent,
    required this.currentId,
    required this.takenNames,
    required this.trained,
    required this.lastDone,
    required this.names,
    required this.timed,
    required this.variants,
    required this.menuEnd,
    required this.onMenuShown,
    required this.onMenuHidden,
    required this.arriving,
  });

  /// Rows that show up now grow in (see [_DayList.arriving]).
  final bool arriving;

  final WorkoutSplit split;

  /// Its unsaved edits, null without any.
  final SplitDraftEntry? entry;
  final bool isCurrent;

  /// The current split's id.
  final int Function() currentId;

  /// The other splits' names, normalized.
  final Set<String> Function() takenNames;

  /// "trained 2 days ago".
  final String trained;

  /// When each saved day (by position) was last trained.
  final Map<int, DateTime> lastDone;
  final Map<int, String> names;
  final Set<int> timed;
  final Map<(int, int), String> variants;

  /// Keys the menu's last row, so the page can scroll it into view.
  final GlobalKey menuEnd;
  final void Function(BuildContext section, GlobalKey menuEnd) onMenuShown;
  final VoidCallback onMenuHidden;

  @override
  State<_SplitSection> createState() => _SplitSectionState();
}

class _SplitSectionState extends State<_SplitSection> {
  final _kept = KeptParts();

  WorkoutSplit get split => widget.split;

  String _nameOf(int id) => widget.names[id] ?? unknownExerciseName;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final drafts = context.read<SplitDraftsCubit>();
    final fallback = defaultSetTargetOf(context);
    final entry = widget.entry;
    final draft =
        entry?.draft ?? SplitDraft.fromSplit(split, fallback: fallback);
    final base = entry?.base ?? draft;
    final diff = diffSplit(
      base,
      draft,
      nameOf: _nameOf,
      timed: widget.timed,
      variants: widget.variants,
    );
    // Opaque: sections pass over each other while the order slides.
    return ColoredBox(
      color: theme.colors.background,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _SplitHeader(
              title: draft.title,
              onRename: (typed) {
                final title = freeName(typed, widget.takenNames());
                drafts.edit(
                  split,
                  (current) => current.copyWith(title: title),
                  fallback: fallback,
                  note: SplitEditNote('Split renamed', title),
                );
              },
              menu: (rename) => _menu(context, draft, rename),
            ),
            Row(
              children: <Widget>[
                // Comes and goes from the side while Make current slides
                // the splits, so it moves with them instead of popping.
                AnimatedReveal(
                  axis: Axis.horizontal,
                  child: widget.isCurrent
                      ? Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FBadge(child: const Text('Current')),
                        )
                      : null,
                ),
                Flexible(
                  child: Text(
                    '${plural('day', draft.days.length)}, ${widget.trained}',
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AnimatedReveal(
              child: diff.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DraftStrip(
                        count: diff.count,
                        last: entry?.lastEdit?.label,
                        onUndo: () => drafts.undo(split.id),
                        onReview: () => showReviewChangesSheet(
                          context,
                          split: split,
                          names: widget.names,
                          timed: widget.timed,
                          variants: widget.variants,
                        ),
                      ),
                    ),
            ),
            // Making the split current changes nothing about its days.
            _kept.part(
              'days',
              [
                split,
                entry,
                fallback,
                widget.names,
                widget.timed,
                for (final day in split.splitDays) widget.lastDone[day.id],
              ],
              () => LaterFrame(
                frames: 1,
                child: _DayList(
                  split: split,
                  draft: draft,
                  base: base,
                  diff: diff,
                  fallback: fallback,
                  lastDone: widget.lastDone,
                  names: widget.names,
                  timed: widget.timed,
                  arriving: widget.arriving,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menu(BuildContext context, SplitDraft draft, VoidCallback rename) {
    void act(_SplitAction action) => _onAction(context, action, draft);
    return AppMenu(
      tooltip: 'Split options',
      onChange: (shown) => shown
          ? widget.onMenuShown(context, widget.menuEnd)
          : widget.onMenuHidden(),
      actions: [
        // Once the menu is gone, so the name keeps the focus.
        MenuAction(
          icon: FLucideIcons.pencil,
          label: 'Rename',
          afterClose: true,
          onPress: rename,
        ),
        if (!widget.isCurrent)
          MenuAction(
            icon: FLucideIcons.pin,
            label: 'Make current',
            onPress: () => act(_SplitAction.makeCurrent),
          ),
        MenuAction(
          icon: FLucideIcons.copy,
          label: 'Duplicate',
          onPress: () => act(_SplitAction.duplicate),
        ),
        MenuAction(
          icon: FLucideIcons.share,
          label: 'Share',
          onPress: () => act(_SplitAction.share),
        ),
        MenuAction.destructive(
          label: 'Delete',
          labelKey: widget.menuEnd,
          onPress: () => act(_SplitAction.delete),
        ),
      ],
    );
  }

  Future<void> _onAction(
    BuildContext context,
    _SplitAction action,
    SplitDraft draft,
  ) async {
    final drafts = context.read<SplitDraftsCubit>();
    final settings = SettingsCubit.maybeOf(context);
    final repo = RepositoryScope.maybeOf(context);
    switch (action) {
      case _SplitAction.makeCurrent:
        settings?.setCurrentSplit(split.id, previous: widget.currentId());
        // Follow it to the top of the list.
        // On the sections' clock (`SlidingColumn`), so both move as one.
        final position = Scrollable.maybeOf(context)?.position;
        if (position != null && position.pixels > position.minScrollExtent) {
          if (Motion.reduced(context)) {
            position.jumpTo(position.minScrollExtent);
          } else {
            unawaited(
              position.animateTo(
                position.minScrollExtent,
                duration: Motion.roomIn,
                curve: Motion.enter,
              ),
            );
          }
        }
      case _SplitAction.duplicate:
        if (repo == null) return;
        try {
          final copy = WorkoutSplit();
          draft.writeTo(copy);
          await createSplit(
            repo,
            title: '${draft.title} copy',
            description: copy.description,
            days: copy.splitDays,
          );
        } catch (error, stackTrace) {
          AppLog.error('split-duplicate', error, stackTrace);
        }
      case _SplitAction.share:
        // What the page shows: the draft, unsaved edits included.
        final shown = WorkoutSplit()..id = split.id;
        draft.writeTo(shown);
        await showShareSplitSheet(context, splits: [shown]);
      case _SplitAction.delete:
        final confirmed = await showConfirmSheet(
          context,
          title: 'Delete ${split.title}?',
          message:
              'This deletes the split and its days. Workouts you logged '
              'stay in History.',
          confirmLabel: 'Delete split',
          cancelLabel: 'Keep split',
          tone: ConfirmTone.destructive,
        );
        if (!confirmed || repo == null || !context.mounted) return;
        final deleted = await tryWrite(
          context,
          'split-delete',
          () => repo.splits.delete(split.id),
          message: 'Could not delete the split.',
        );
        if (!deleted) return;
        drafts.discard(split.id);
        settings?.forgetSplit(split.id);
    }
  }
}

class _DayList extends StatelessWidget {
  const _DayList({
    required this.split,
    required this.draft,
    required this.base,
    required this.diff,
    required this.fallback,
    required this.lastDone,
    required this.names,
    required this.timed,
    required this.arriving,
  });

  /// Removed days that show up now grow in; ones already removed when the
  /// splits first show are simply there.
  final bool arriving;

  final WorkoutSplit split;
  final SplitDraft draft;
  final SplitDraft base;
  final SplitDiff diff;
  final SetTarget fallback;
  final Map<int, DateTime> lastDone;
  final Map<int, String> names;
  final Set<int> timed;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final drafts = context.read<SplitDraftsCubit>();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
      // Over the rows, which paint their own background.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ReorderList(
            onReorderItem: (oldIndex, newIndex) => drafts.edit(
              split,
              (current) => current.reorderDay(oldIndex, newIndex),
              fallback: fallback,
              note: SplitEditNote('Day moved', draft.days[oldIndex].title),
            ),
            children: <Widget>[
              for (final (i, day) in draft.days.indexed)
                _DayRow(
                  key: ValueKey(
                    'split-day-${split.id}-${day.origin ?? 'new'}-$i',
                  ),
                  split: split,
                  index: i,
                  day: day,
                  tag: diff.newDays.contains(i)
                      ? 'New'
                      : diff.changedDays.contains(i)
                      ? 'Edited'
                      : null,
                  lastDone: lastDone[day.id],
                  names: names,
                  timed: timed,
                  onDelete: () => drafts.edit(
                    split,
                    (current) => current.removeDay(i),
                    fallback: fallback,
                    note: SplitEditNote('Day deleted', day.title),
                  ),
                ),
            ],
          ),
          for (final origin in diff.removedDays)
            AnimatedReveal(
              key: ValueKey('removed-day-$origin'),
              appear: arriving,
              child: RemovedRow(
                what: 'deleted',
                label: base.days[origin].title,
                onRestore: () {
                  if (_splitIsFull(context, draft)) return;
                  drafts.edit(
                    split,
                    (current) => current.restoreDay(base, origin),
                    fallback: fallback,
                    note: SplitEditNote(
                      'Day restored',
                      base.days[origin].title,
                    ),
                  );
                },
              ),
            ),
          FTappable(
            onPress: () {
              if (_splitIsFull(context, draft)) return;
              final index = draft.days.length;
              drafts.edit(
                split,
                (current) => current.addDay('Day ${index + 1}'),
                fallback: fallback,
                note: SplitEditNote('Day added', 'Day ${index + 1}'),
              );
              pushTo<void>(
                context,
                SplitDayEditorPage(splitId: split.id, dayIndex: index),
                offScreen: SplitDayEditorPage.offScreen,
              );
            },
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: <Widget>[
                  AppIcon(
                    FLucideIcons.plus,
                    size: 18,
                    color: theme.colors.mutedForeground,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Add day',
                    style: theme.typography.body.sm.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The split's name with its menu. Rename turns the name itself into the
/// field: a field grows out around it (the name never moves), the keyboard
/// comes up with the name selected, and the menu gives way to Done.
class _SplitHeader extends StatefulWidget {
  const _SplitHeader({
    required this.title,
    required this.onRename,
    required this.menu,
  });

  final String title;
  final ValueChanged<String> onRename;

  /// The split's menu; its Rename calls the callback it is given.
  final Widget Function(VoidCallback rename) menu;

  @override
  State<_SplitHeader> createState() => _SplitHeaderState();
}

class _SplitHeaderState extends State<_SplitHeader>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  final _focus = FocusNode(debugLabel: 'split name');
  late final AnimationController _field = AnimationController(
    vsync: this,
    duration: Motion.state,
  );
  late final CurvedAnimation _grow = CurvedAnimation(
    parent: _field,
    curve: Motion.enter,
    reverseCurve: Motion.exit,
  );
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    // Leaving the field saves, as Done does.
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish();
    });
  }

  @override
  void dispose() {
    _grow.dispose();
    _field.dispose();
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _rename() {
    if (_editing || !mounted) return;
    _controller.text = widget.title;
    setState(() => _editing = true);
    Motion.reduced(context) ? _field.value = 1 : _field.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editing) return;
      _focus.requestFocus();
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    });
  }

  /// A blank name keeps the old one.
  void _finish({bool save = true}) {
    if (!_editing) return;
    final name = _controller.text.trim();
    setState(() => _editing = false);
    Motion.reduced(context) ? _field.value = 0 : _field.reverse();
    if (_focus.hasFocus) _focus.unfocus();
    if (save && name.isNotEmpty && name != widget.title) {
      widget.onRename(name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final base = theme.typography.body.md;
    // Spelled out, so the field draws the name exactly where the text did.
    final style = base.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: base.letterSpacing ?? 0,
      wordSpacing: base.wordSpacing ?? 0,
      color: theme.colors.foreground,
      height: isTightOf(context) ? 1.2 : null,
    );
    final name = widget.title.isEmpty ? 'Untitled split' : widget.title;
    return Row(
      children: <Widget>[
        Expanded(
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              AnimatedBuilder(
                animation: _grow,
                builder: (context, _) {
                  final t = _grow.value;
                  if (t == 0) return const SizedBox.shrink();
                  return Positioned(
                    left: -10 * t,
                    right: -10 * t,
                    top: -7 * t,
                    bottom: -7 * t,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colors.muted.withValues(alpha: t),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: theme.colors.primary.withValues(
                            alpha: 0.55 * t,
                          ),
                          width: 1.5,
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (_editing)
                Material(
                  type: MaterialType.transparency,
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): () =>
                          _finish(save: false),
                    },
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      inputFormatters: [TextLimitFormatter(maxNameLength)],
                      style: style,
                      maxLines: null,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.words,
                      cursorColor: theme.colors.primary,
                      onSubmitted: (_) => _finish(),
                      onTapOutside: (_) => _focus.unfocus(),
                      decoration: InputDecoration.collapsed(
                        hintText: 'Split name',
                        hintStyle: style.copyWith(
                          color: theme.colors.mutedForeground,
                        ),
                      ),
                    ),
                  ),
                )
              else
                Text(
                  name,
                  maxLines: isTightOf(context) ? 3 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
            ],
          ),
        ),
        AnimatedSwitcher(
          duration: Motion.of(context, Motion.label),
          switchInCurve: Motion.enter,
          switchOutCurve: Motion.exit,
          // The button on its way out takes no taps and reads to no one.
          transitionBuilder: (child, animation) {
            final leaving =
                child.key !=
                (_editing ? const ValueKey('done') : const ValueKey('menu'));
            return IgnorePointer(
              ignoring: leaving,
              child: ExcludeSemantics(
                excluding: leaving,
                child: FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.8, end: 1).animate(animation),
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: _editing
              ? AppIconButton(
                  key: const ValueKey('done'),
                  icon: FLucideIcons.check,
                  tooltip: 'Done renaming',
                  onPress: _finish,
                )
              : KeyedSubtree(
                  key: const ValueKey('menu'),
                  child: widget.menu(_rename),
                ),
        ),
      ],
    );
  }
}

/// A day of the split: a tap edits it; holding it lifts it to reorder;
/// hovering it with a mouse peeks at what it holds; two swipes left delete it.
class _DayRow extends StatefulWidget {
  const _DayRow({
    super.key,
    required this.split,
    required this.index,
    required this.day,
    required this.tag,
    required this.lastDone,
    required this.names,
    required this.timed,
    required this.onDelete,
  });

  final WorkoutSplit split;
  final int index;
  final DayDraft day;

  /// "New" or "Edited" while it has unsaved changes.
  final String? tag;
  final DateTime? lastDone;
  final Map<int, String> names;
  final Set<int> timed;
  final VoidCallback onDelete;

  @override
  State<_DayRow> createState() => _DayRowState();
}

class _DayRowState extends State<_DayRow> {
  bool _hovered = false;
  Timer? _hoverTimer;
  Peek? _peek;

  @override
  void dispose() {
    _hoverTimer?.cancel();
    _peek?.close();
    super.dispose();
  }

  void _closePeek() {
    _hoverTimer?.cancel();
    _peek?.close();
  }

  void _showPeek() {
    // While it is dragged, the row is drawn in the overlay, outside its list.
    if (!mounted || SliverReorderableList.maybeOf(context) == null) return;
    final day = widget.day;
    _peek = Peek.show(
      context,
      builder: (_) => _DayPeekCard(
        day: day,
        tag: widget.tag,
        lastDone: widget.lastDone,
        names: widget.names,
        timed: widget.timed,
      ),
    );
  }

  void _onHover(bool hovered) {
    setState(() => _hovered = hovered);
    _closePeek();
    if (hovered) {
      _hoverTimer = Timer(const Duration(milliseconds: 450), _showPeek);
    }
  }

  void _open() {
    _closePeek();
    pushTo<void>(
      context,
      SplitDayEditorPage(splitId: widget.split.id, dayIndex: widget.index),
      offScreen: SplitDayEditorPage.offScreen,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final day = widget.day;
    final tag = widget.tag;
    return SwipeToDelete(
      canDelete: true,
      onDelete: widget.onDelete,
      surface: theme.colors.background,
      // Over the grip, a drag reorders instead.
      ignoreFromStart: DragGrip.size,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: <Widget>[
            Listener(
              onPointerDown: (_) => _closePeek(),
              child: HoldToReorder(
                index: widget.index,
                child: FTappable(
                  onPress: _open,
                  onHoverChange: _onHover,
                  child: AnimatedContainer(
                    duration: Motion.of(context, Motion.press),
                    curve: Motion.enter,
                    constraints: const BoxConstraints(minHeight: 58),
                    padding: const EdgeInsets.fromLTRB(DragGrip.size, 8, 12, 8),
                    decoration: BoxDecoration(
                      color: _hovered
                          ? theme.colors.secondary
                          : theme.colors.background,
                      border: Border(
                        bottom: BorderSide(color: theme.colors.border),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 6,
                                children: <Widget>[
                                  Text(
                                    day.title.isEmpty
                                        ? 'Untitled day'
                                        : day.title,
                                    style: theme.typography.body.sm.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (tag != null) DraftTag(tag),
                                ],
                              ),
                              Text(
                                '${plural('exercise', day.exercises.length)}, '
                                '${setCountsLabel(day.workingSetCount, day.warmupCount)}',
                                style: theme.typography.body.xs.copyWith(
                                  color: theme.colors.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                        AppIcon(
                          FLucideIcons.chevronRight,
                          size: 18,
                          color: theme.colors.mutedForeground,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Beside the hold, not in it: the grip lifts the day as soon as
            // the finger moves, and a tap on it does not open the day.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: DragGrip(index: widget.index),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a day holds, at a glance: its exercises with their planned sets,
/// and when it was last trained.
class _DayPeekCard extends StatelessWidget {
  const _DayPeekCard({
    required this.day,
    required this.tag,
    required this.lastDone,
    required this.names,
    required this.timed,
  });

  final DayDraft day;
  final String? tag;
  final DateTime? lastDone;
  final Map<int, String> names;
  final Set<int> timed;

  /// Exercises listed before "and N more".
  static const _listed = 6;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    final exercises = day.exercises;
    final last = lastDone;
    final tag = this.tag;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        decoration: BoxDecoration(
          color: theme.colors.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.colors.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    day.title.isEmpty ? 'Untitled day' : day.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.md.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (tag != null) DraftTag(tag),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${plural('exercise', exercises.length)}, '
              '${setCountsLabel(day.workingSetCount, day.warmupCount)} · '
              '${last == null ? 'not trained yet' : 'last trained ${agoLabel(last)}'}',
              style: muted,
            ),
            if (day.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                day.description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ],
            const SizedBox(height: 10),
            if (exercises.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'No exercises yet. Tap the day to add some.',
                  style: muted,
                ),
              )
            else ...[
              for (final exercise in exercises.take(_listed))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        exercise.nameWith(
                          (id) => names[id] ?? unknownExerciseName,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.sm.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        setsSummary(
                          exercise.sets,
                          timed: timed.contains(exercise.exerciseId),
                        ),
                        style: muted,
                      ),
                    ],
                  ),
                ),
              if (exercises.length > _listed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    'and ${exercises.length - _listed} more',
                    style: muted,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Whether no day can be added to [draft], saying so.
bool _splitIsFull(BuildContext context, SplitDraft draft) {
  if (!draft.isFull) return false;
  showFailureToast(
    context,
    'A split holds at most $maxPlanDays days.',
    duration: const Duration(seconds: 5),
  );
  return true;
}
