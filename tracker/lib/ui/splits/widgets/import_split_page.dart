import 'dart:async';
import 'dart:math' as math;

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/set_badge.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/widgets/share_split_sheet.dart';

/// Opens [text], a shared split from anywhere (a file, a QR code, a pasted
/// message), on the Import page in the Splits tab; says why when it is not
/// a split.
void openSharedSplit(BuildContext context, String text) =>
    _openSplit(context, () => parseSharedSplits(text));

/// [openSharedSplit] for a file's bytes.
void openSharedSplitFile(BuildContext context, List<int> bytes) =>
    _openSplit(context, () => parseSharedSplitFile(bytes));

void _openSplit(BuildContext context, SplitBundle Function() read) {
  final SplitBundle bundle;
  try {
    bundle = read();
  } on SplitShareException catch (error) {
    showFToast(
      context: context,
      title: const Text("Couldn't open the split"),
      description: Text(error.message),
      duration: const Duration(seconds: 5),
    );
    return;
  }
  final page = ImportSplitPage(bundle: bundle);
  final home = HomePageSingleton();
  if (home.indexSetState != null && home.navigatorOf != null) {
    home.pushInTab(TabName.splits, slideRoute(context, page));
  } else {
    unawaited(pushTo(context, page));
  }
}

/// A shared split before it is saved: its days and exercises, the name it
/// gets here, which exercises are new to this library. Nothing is written
/// until Import.
class ImportSplitPage extends StatefulWidget {
  const ImportSplitPage({super.key, required this.bundle});

  final SplitBundle bundle;

  @override
  State<ImportSplitPage> createState() => _ImportSplitPageState();
}

class _ImportSplitPageState extends State<ImportSplitPage> with DataRefresh {
  SplitImportPlan? _plan;
  bool _makeCurrent = false;
  bool _saving = false;
  bool _didLoad = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didLoad) return;
    _didLoad = true;
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null) {
      _plan = planSplitImport(
        widget.bundle,
        library: const [],
        splitTitles: const [],
      );
      return;
    }
    unawaited(refreshData());
  }

  // What is new and what its name is taken by follow the library.
  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
    repo.splits.watchChanges(),
  ];

  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    // Its own import changes both: the page is then on its way out.
    if (repo == null || _saving) return;
    final plan = await planImport(repo, widget.bundle);
    if (mounted && !_saving) setState(() => _plan = plan);
  }

  Future<void> _import() async {
    final repo = RepositoryScope.maybeOf(context);
    if (_plan == null || repo == null || _saving) return;
    setState(() => _saving = true);
    try {
      // Planned again: the library may have changed since the preview.
      final plan = await planImport(repo, widget.bundle);
      final ids = await importSplits(repo, plan);
      if (!mounted) return;
      final settings = SettingsCubit.maybeOf(context);
      if (_makeCurrent && ids.length == 1 && settings != null) {
        settings.setCurrentSplit(
          ids.single,
          previous: settings.state.currentSplitId,
        );
      }
      showFToast(
        context: context,
        title: Text(
          ids.length == 1
              ? 'Added ${plan.titles.single} to your splits'
              : 'Added ${ids.length} splits',
        ),
        duration: const Duration(seconds: 3),
      );
      Navigator.of(context).pop();
    } catch (error, stackTrace) {
      AppLog.error('import-split', error, stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      showFToast(
        context: context,
        title: const Text("Couldn't import the split."),
        duration: const Duration(seconds: 4),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final bundle = widget.bundle;
    final several = bundle.splits.length > 1;
    return Column(
      children: <Widget>[
        Expanded(
          child: CustomScrollView(
            slivers: <Widget>[
              CustomAppBar(
                context,
                title: several ? 'Import splits' : 'Import split',
              ),
              if (plan != null)
                // As wide as [MaxWidth] lets the rest of the page be.
                SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final side = math.max(
                      16.0,
                      (constraints.crossAxisExtent - MaxWidth.defaultMaxWidth) /
                          2,
                    );
                    return SliverPadding(
                      padding: EdgeInsets.fromLTRB(side, 4, side, 24),
                      sliver: SliverMainAxisGroup(
                        slivers: <Widget>[
                          for (final (i, split) in bundle.splits.indexed)
                            ..._splitSlivers(
                              context,
                              split: split,
                              title: plan.titles[i],
                              plan: plan,
                              first: i == 0,
                            ),
                          SliverPadding(
                            padding: const EdgeInsets.only(top: 16),
                            sliver: SliverToBoxAdapter(
                              child: _Summary(
                                plan: plan,
                                makeCurrent: several ? null : _makeCurrent,
                                onMakeCurrent: (value) =>
                                    setState(() => _makeCurrent = value),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: FButton(
                      variant: .outline,
                      onPress: _saving
                          ? null
                          : () => Navigator.of(context).maybePop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: FButton(
                      onPress: plan == null || _saving ? null : _import,
                      child: Text(several ? 'Import splits' : 'Import split'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A split's name over a card of its days. Each day's name and each of its
/// exercises is built only once it scrolls into view: a short code can hold
/// thousands.
List<Widget> _splitSlivers(
  BuildContext context, {
  required SharedSplit split,
  required String title,
  required SplitImportPlan plan,
  required bool first,
}) {
  // A day's name (no row), then its rows.
  final entries = [
    for (final day in split.days) ...[
      (day: day, row: -1),
      for (var row = 0; row < day.items.length; row++) (day: day, row: row),
    ],
  ];
  return [
    SliverPadding(
      padding: EdgeInsets.only(top: first ? 0 : 24, bottom: 10),
      sliver: SliverToBoxAdapter(
        child: _SplitHeading(split: split, title: title, plan: plan),
      ),
    ),
    if (entries.isNotEmpty)
      DecoratedSliver(
        decoration: context.theme.cardStyle.decoration,
        sliver: SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final (:day, :row) = entries[i];
            final last = row == day.items.length - 1;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                // Under a day, the divider sits right below its padding.
                row >= 0 ? 14 : (i > 0 ? 0 : 10),
                12,
                last ? 10 : 0,
              ),
              child: row < 0
                  ? _DayHeading(day: day, divided: i > 0)
                  : _ItemPreview(item: day.items[row], plan: plan),
            );
          },
        ),
      ),
  ];
}

class _SplitHeading extends StatelessWidget {
  const _SplitHeading({
    required this.split,
    required this.title,
    required this.plan,
  });

  final SharedSplit split;
  final String title;
  final SplitImportPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final renamed = title != split.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          title,
          style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          renamed
              ? 'You already have a split called ${split.title}, so this '
                    'one is saved as $title.'
              : bundleSummary(
                  SplitBundle(
                    splits: [split],
                    exercises: plan.bundle.exercises,
                  ),
                ),
          style: theme.typography.body.xs.copyWith(color: muted),
        ),
        if (split.description.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(split.description, style: theme.typography.body.sm),
        ],
        if (split.days.isEmpty) ...[
          const SizedBox(height: 10),
          Text(
            'No days yet.',
            style: theme.typography.body.sm.copyWith(color: muted),
          ),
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
  const _ItemPreview({required this.item, required this.plan});

  final SharedItem item;
  final SplitImportPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              item.movement?.label ??
                  plan.bundle.exercises[item.exercise!].title,
              style: theme.typography.body.sm.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
            if (item.movement != null)
              FBadge(variant: .outline, child: const Text('Your choice'))
            else if (plan.isNew(item.exercise!))
              FBadge(variant: .outline, child: const Text('New exercise')),
          ],
        ),
        const SizedBox(height: 5),
        for (final (i, line) in setLines(item.sets).indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 3),
            child: _SetLine(
              line: line,
              timed:
                  item.exercise != null &&
                  plan.bundle.exercises[item.exercise!].timed,
            ),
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
    return Semantics(
      label:
          '${line.count} ${line.warmup ? 'warm-up' : 'working'} '
          '${line.count == 1 ? 'set' : 'sets'} of '
          '${line.target.describe(timed: timed)}',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: <Widget>[
          if (line.warmup)
            const SetBadge(label: 'W', warmup: true, size: 18)
          else
            const SizedBox(width: 18),
          const SizedBox(width: 6),
          Text(
            line.warmup ? 'Warm-up' : 'Working set',
            style: theme.typography.body.xs.copyWith(color: muted, height: 1.4),
          ),
          const Spacer(),
          Text(
            '${line.count} × '
            '${timed ? line.target.timeLabel : line.target.label}',
            style: theme.typography.body.sm.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.4,
              color: line.warmup ? muted : theme.colors.foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.plan,
    required this.makeCurrent,
    required this.onMakeCurrent,
  });

  final SplitImportPlan plan;

  /// Null when importing several splits: none of them is made current.
  final bool? makeCurrent;
  final ValueChanged<bool> onMakeCurrent;

  @override
  Widget build(BuildContext context) {
    final names = [
      for (final index in plan.newExercises) plan.bundle.exercises[index].title,
    ];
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
                  ? 'Matched to yours by name.'
                  : '${_list(names)} will be added. The rest match yours by '
                        'name.',
            ),
          ),
          if (current != null)
            FItem(
              title: const Text('Make it my current split'),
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
  if (names.length <= 4) {
    if (names.length == 1) return names.single;
    return '${names.sublist(0, names.length - 1).join(', ')} and '
        '${names.last}';
  }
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
