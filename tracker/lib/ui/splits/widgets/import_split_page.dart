import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/set_badge.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/import/view_models/import_cubit.dart';
import 'package:tracker/ui/import/widgets/import_flow.dart';
import 'package:tracker/ui/import/widgets/import_question.dart';
import 'package:tracker/ui/import/widgets/import_words.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/widgets/share_split_sheet.dart';

/// Opens [text], a shared split from anywhere (a file, a QR code, a pasted
/// message), on the Import page in the Splits tab; says why when it is not
/// a split. Read in an isolate: a short link can hold megabytes.
Future<void> openSharedSplit(BuildContext context, String text) =>
    _openSplit(context, parseSharedSplits, text);

/// [openSharedSplit] for a file's bytes.
Future<void> openSharedSplitFile(BuildContext context, List<int> bytes) =>
    _openSplit(context, parseSharedSplitFile, bytes);

Future<void> _openSplit<T>(
  BuildContext context,
  SplitBundle Function(T) read,
  T shared,
) async {
  final SplitBundle bundle;
  try {
    bundle = await compute(read, shared);
  } catch (error, stackTrace) {
    final known = error is SplitShareException;
    if (!known) AppLog.error('open-split', error, stackTrace);
    if (!context.mounted) return;
    showFailureToast(
      context,
      'Could not open the split.',
      description: known ? error.message : null,
      duration: const Duration(seconds: 5),
    );
    return;
  }
  if (!context.mounted) return;
  final page = ImportSplitPage(bundle: bundle);
  final home = HomePageSingleton();
  if (home.indexSetState != null && home.navigatorOf != null) {
    home.pushInTab(TabName.splits, slideRoute(context, page));
  } else {
    unawaited(pushTo(context, page));
  }
}

/// A shared split before it is saved: what looks like something here is asked
/// about first, then come its days and exercises as they will be here.
/// Nothing is written until Import.
class ImportSplitPage extends StatefulWidget {
  const ImportSplitPage({super.key, required this.bundle});

  final SplitBundle bundle;

  @override
  State<ImportSplitPage> createState() => _ImportSplitPageState();
}

class _ImportSplitPageState extends State<ImportSplitPage> {
  late final Backup _incoming = Backup.ofShare(widget.bundle);
  bool _makeCurrent = false;

  bool get _several => widget.bundle.splits.length > 1;

  /// Kept while the answers stay the same: a shared code can hold thousands
  /// of rows.
  (BackupMerge, _Preview)? _kept;

  _Preview _previewOf(ImportState state) {
    if (_kept case (final merge, final preview)
        when identical(merge, state.merge)) {
      return preview;
    }
    final preview = _Preview.of(state);
    _kept = (state.merge, preview);
    return preview;
  }

  List<Widget> _overview(
    BuildContext context,
    ImportCubit cubit,
    ImportState state,
  ) {
    final preview = _previewOf(state);
    return [
      if (state.merge.questions.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: ImportAnswers(cubit: cubit, state: state),
          ),
        ),
      SliverList.builder(
        itemCount: preview.entries.length,
        itemBuilder: (context, i) => _entry(preview, i),
      ),
      if (preview.imports)
        SliverPadding(
          padding: const EdgeInsets.only(top: 16),
          sliver: SliverToBoxAdapter(
            child: _Summary(
              newExercises: preview.newExercises,
              makeCurrent: _several ? null : _makeCurrent,
              onMakeCurrent: (value) => setState(() => _makeCurrent = value),
            ),
          ),
        ),
    ];
  }

  Widget _entry(_Preview preview, int i) {
    final entries = preview.entries;
    final (split: index, :day, :row) = entries[i];
    if (day == null) {
      return Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : 24, bottom: 10),
        child: _SplitHeading(split: preview.splits[index]),
      );
    }
    final first = entries[i - 1].day == null;
    return _CardPiece(
      first: first,
      last: i == entries.length - 1 || entries[i + 1].day == null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          // Under a day, the divider sits right below its padding.
          row >= 0 ? 14 : (first ? 10 : 0),
          12,
          row == day.items.length - 1 ? 10 : 0,
        ),
        child: row < 0
            ? _DayHeading(day: day, divided: !first)
            : _ItemPreview(item: day.items[row], preview: preview),
      ),
    );
  }

  void _imported(BuildContext context, ImportState state, BackupMerge merge) {
    final settings = SettingsCubit.maybeOf(context);
    final id = merge.splitIds[_incoming.splits.first.id];
    if (_makeCurrent && !_several && id != null && settings != null) {
      settings.setCurrentSplit(id, previous: settings.state.currentSplitId);
    }
    final split = [
      ...merge.splits,
      ...merge.changedSplits,
    ].where((split) => split.id == id).firstOrNull;
    final added = merge.changedSplits.isEmpty;
    showToast(
      context,
      _several || split == null
          ? added
                ? 'Added ${merge.splits.length} splits'
                : 'Splits imported'
          : added
          ? 'Added ${split.title} to your splits'
          : 'Updated ${split.title}',
      description: _several && !added
          ? importSentence(state, done: true)
          : null,
      duration: const Duration(seconds: 3),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _several ? 'Import splits' : 'Import split';
    return ImportFlow(
      incoming: _incoming,
      title: title,
      importLabel: title,
      overview: _overview,
      onImported: _imported,
    );
  }
}

/// A split of the page: as it will be here, and what is said about it.
typedef _PreviewSplit = ({SharedSplit split, String about});

/// The shared splits as they come out with the answers as they are.
class _Preview {
  _Preview({
    required this.splits,
    required this.exercises,
    required this.newExercises,
    required this.imports,
  });

  factory _Preview.of(ImportState state) {
    final merge = state.merge;
    final questions = {
      for (final question in merge.questions)
        if (question is SplitQuestion) question.id: question,
    };
    final written = {
      for (final split in [...merge.splits, ...merge.changedSplits])
        split.id: split,
    };
    final library = {
      for (final exercise in [
        ...state.current.exercises,
        ...merge.changedExercises,
        ...merge.exercises,
      ])
        exercise.id: exercise,
    };
    // One that stays as it is only says so.
    final results = [
      for (final split in state.incoming.splits)
        written[merge.splitIds[split.id]] ??
            WorkoutSplit(title: questions[split.id]?.mine.title ?? split.title),
    ];
    final bundle = SplitBundle.of(results, library);
    return _Preview(
      splits: [
        for (final (i, split) in state.incoming.splits.indexed)
          (
            split: bundle.splits[i],
            about: switch (questions[split.id]) {
              SplitQuestion(pick: ImportPick.mine) =>
                'Yours stays as it is. Nothing is imported.',
              SplitQuestion(pick: ImportPick.merge) =>
                'Yours, with what you chose from the shared one.',
              SplitQuestion(pick: ImportPick.theirs) =>
                'The shared plan takes the place of yours. Past workouts '
                    'stay.',
              _ when bundle.splits[i].title != split.title =>
                'You already have a split called ${split.title}, so this '
                    'one is saved as ${bundle.splits[i].title}.',
              _ => bundleSummary(
                SplitBundle(
                  splits: [bundle.splits[i]],
                  exercises: bundle.exercises,
                ),
              ),
            },
          ),
      ],
      exercises: bundle.exercises,
      newExercises: {
        for (final exercise in merge.exercises)
          nameAndKind(exercise.title, exercise.timed): exercise.title,
      },
      imports: written.isNotEmpty,
    );
  }

  final List<_PreviewSplit> splits;

  /// What the rows' exercise numbers name.
  final List<SharedExercise> exercises;

  /// The exercises that come with the splits: name and kind, and the name.
  final Map<(String, bool), String> newExercises;

  /// Whether any split is written.
  final bool imports;

  bool isNew(SharedExercise exercise) =>
      newExercises.containsKey(nameAndKind(exercise.title, exercise.timed));

  // Every split's name, days and exercises in one list, so that only what is
  // in view is built: a short code can hold hundreds of splits and thousands
  // of rows.
  late final List<_Entry> entries = [
    for (final (i, (:split, about: _)) in splits.indexed) ...[
      (split: i, day: null, row: -1),
      for (final day in split.days) ...[
        (split: i, day: day, row: -1),
        for (var row = 0; row < day.items.length; row++)
          (split: i, day: day, row: row),
      ],
    ],
  ];
}

/// A line of the page: a split's name (no day), a day's name (no row), or a
/// row of that day.
typedef _Entry = ({int split, SharedDay? day, int row});

/// The part of a card behind one line of it, so that a card of thousands of
/// lines can be a stretch of a lazy list. Only the [first] and [last] show
/// its rounded ends.
class _CardPiece extends StatelessWidget {
  const _CardPiece({
    required this.first,
    required this.last,
    required this.child,
  });

  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _CardPiecePainter(
      context.theme.cardStyle.decoration,
      first: first,
      last: last,
    ),
    child: child,
  );
}

class _CardPiecePainter extends CustomPainter {
  const _CardPiecePainter(
    this.decoration, {
    required this.first,
    required this.last,
  });

  final Decoration decoration;
  final bool first;
  final bool last;

  /// How far the card goes on past a cut end: more than its corners.
  static const _beyond = 64.0;

  @override
  void paint(Canvas canvas, Size size) {
    final box = decoration.createBoxPainter(() {});
    canvas.save();
    // One pixel under the next piece, or a line shows between the two where
    // they meet inside a pixel.
    canvas.clipRect(
      Rect.fromLTRB(
        -_beyond,
        first ? -_beyond : 0,
        size.width + _beyond,
        size.height + (last ? _beyond : 1),
      ),
    );
    final top = first ? 0.0 : -_beyond;
    box.paint(
      canvas,
      Offset(0, top),
      ImageConfiguration(
        size: Size(size.width, size.height + (last ? 0 : _beyond) - top),
      ),
    );
    canvas.restore();
    box.dispose();
  }

  @override
  bool shouldRepaint(_CardPiecePainter old) =>
      old.decoration != decoration || old.first != first || old.last != last;
}

class _SplitHeading extends StatelessWidget {
  const _SplitHeading({required this.split});

  final _PreviewSplit split;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final (split: SharedSplit(:title, :description), :about) = split;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          title,
          style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          about,
          style: theme.typography.body.xs.copyWith(color: muted, height: 1.35),
        ),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(description, style: theme.typography.body.sm),
        ],
      ],
    );
  }
}

class _DayHeading extends StatelessWidget {
  const _DayHeading({required this.day, required this.divided});

  final SharedDay day;

  /// Under another day, so ruled off from it.
  final bool divided;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (divided) ...[
          Container(height: 1, color: theme.colors.border),
          const SizedBox(height: 10),
        ],
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                day.title,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              day.items.length == 1
                  ? '1 exercise'
                  : '${day.items.length} exercises',
              style: theme.typography.body.xs.copyWith(color: muted),
            ),
          ],
        ),
      ],
    );
  }
}

class _ItemPreview extends StatelessWidget {
  const _ItemPreview({required this.item, required this.preview});

  final SharedItem item;
  final _Preview preview;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final exercise = switch (item.exercise) {
      final index? => preview.exercises[index],
      null => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              item.movement?.label ?? exercise!.title,
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
            if (item.movement != null)
              FBadge(variant: .outline, child: const Text('Your choice'))
            else if (preview.isNew(exercise!))
              FBadge(variant: .outline, child: const Text('New exercise')),
          ],
        ),
        const SizedBox(height: 5),
        for (final (i, line) in setLines(item.sets).indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 3),
            child: _SetLine(line: line, timed: exercise?.timed ?? false),
          ),
      ],
    );
  }
}

/// One labelled run of planned sets under its exercise name: the kind
/// ("Warm-up" with the app's dashed W, or "Working set") quiet on the left,
/// its count and rep target in ink at one fixed right edge shared by
/// every line, warm-ups reading quieter. The unit is never repeated,
/// so no line can overflow beside a long exercise name.
class _SetLine extends StatelessWidget {
  const _SetLine({required this.line, this.timed = false});

  final ({bool warmup, int count, SetTarget target}) line;

  /// The exercise is held for a time: targets are seconds.
  final bool timed;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final badge = line.warmup
        ? const SetBadge(label: 'W', warmup: true, size: 18)
        : const SizedBox(width: 18);
    final kind = Text(
      line.warmup ? 'Warm-up' : 'Working set',
      style: theme.typography.body.xs.copyWith(color: muted, height: 1.4),
    );
    final target = Text(
      '${line.count} × '
      '${timed ? line.target.timeLabel : line.target.label}',
      style: theme.typography.body.sm.copyWith(
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: line.warmup ? muted : theme.colors.foreground,
      ),
    );
    return Semantics(
      label:
          '${line.count} ${line.warmup ? 'warm-up' : 'working'} '
          '${line.count == 1 ? 'set' : 'sets'} of '
          '${line.target.describe(timed: timed)}',
      excludeSemantics: true,
      // In large text a long target has no room beside its kind: it goes
      // under it, whole.
      child: isTightOf(context)
          ? Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 8,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[badge, const SizedBox(width: 6), kind],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 24),
                  child: target,
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                badge,
                const SizedBox(width: 6),
                Expanded(child: kind),
                const SizedBox(width: 6),
                target,
              ],
            ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.newExercises,
    required this.makeCurrent,
    required this.onMakeCurrent,
  });

  final Map<(String, bool), String> newExercises;

  /// Null when importing several splits: none of them is made current.
  final bool? makeCurrent;
  final ValueChanged<bool> onMakeCurrent;

  @override
  Widget build(BuildContext context) {
    final names = [...newExercises.values];
    final current = makeCurrent;
    return FCard(
      child: FItemGroup(
        divider: .full,
        children: <FItemMixin>[
          FItem(
            title: Text(
              names.isEmpty
                  ? 'Every exercise is already in your library'
                  : names.length == 1
                  ? '1 exercise is new to your library'
                  : '${names.length} exercises are new to your library',
            ),
            subtitle: wrappingText(
              names.isEmpty
                  ? 'Matched to yours.'
                  : '${_list(names)} will be added.',
            ),
          ),
          if (current != null)
            FItem(
              title: const NameText('Make it my current split'),
              subtitle: wrappingText(
                'Up next in the Workout tab trains from it',
              ),
              suffix: FSwitch(value: current, onChange: onMakeCurrent),
              onPress: () => onMakeCurrent(!current),
            ),
        ],
      ),
    );
  }
}

String _list(List<String> names) {
  if (names.length <= 4) return listed(names);
  return '${names.take(3).join(', ')} and ${names.length - 3} more';
}

/// An exercise's planned sets as lines: runs of the same target and kind
/// in a row collapse into one ("4 × 6-8 reps"), warm-ups on their own.
List<({bool warmup, int count, SetTarget target})> setLines(
  List<SharedSet> sets,
) {
  final lines = <({bool warmup, int count, SetTarget target})>[];
  for (final set in sets) {
    final target = SetTarget(set.reps, set.maxReps);
    final last = lines.lastOrNull;
    if (last != null && last.warmup == set.warmup && last.target == target) {
      lines[lines.length - 1] = (
        warmup: last.warmup,
        count: last.count + 1,
        target: target,
      );
    } else {
      lines.add((warmup: set.warmup, count: 1, target: target));
    }
  }
  return lines;
}
