import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/import/view_models/import_cubit.dart';
import 'package:tracker/ui/import/widgets/import_words.dart';

/// How many of some items come along.
enum _Taken { all, some, none }

_Taken _takenOf(ImportState state, List<ImportItem> items) {
  final n = items.where(state.comes).length;
  return n == 0
      ? _Taken.none
      : n == items.length
      ? _Taken.all
      : _Taken.some;
}

/// A row with a checkbox. With [onOpen] the checkbox is a target of its own
/// and the rest of the row opens what is inside.
class _CheckRow extends StatelessWidget with FItemMixin {
  const _CheckRow({
    required this.taken,
    required this.onTake,
    required this.title,
    required this.subtitle,
    this.onOpen,
    this.open,
  });

  final _Taken taken;

  /// Null when it comes along whatever is chosen.
  final VoidCallback? onTake;
  final String title;
  final String subtitle;
  final VoidCallback? onOpen;

  /// Whether what is inside shows under the row; null when it is a page.
  final bool? open;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final checked = taken != _Taken.none;
    final take = onTake;
    void toggle() {
      Haptics.tick();
      take!();
    }

    // The box only shows it: the row or the square around it is what is
    // tapped, since the box itself is smaller than a finger.
    final box = SizedBox(
      width: 48,
      height: 52,
      child: Center(
        child: ExcludeSemantics(
          child: IgnorePointer(
            child: FCheckbox(
              value: checked,
              enabled: take != null,
              onChange: (_) {},
              style: taken == _Taken.some
                  ? .delta(icon: const FIcon(FLucideIcons.minus))
                  : const .context(),
            ),
          ),
        ),
      ),
    );
    final opens = onOpen;
    return FItem.raw(
      enabled: opens != null || take != null,
      onPress: opens ?? (take == null ? null : toggle),
      semanticsChecked: opens == null ? checked : null,
      semanticsButton: opens != null,
      semanticsExpanded: open,
      style: const .delta(
        rawContentStyle: .delta(padding: .value(EdgeInsets.zero)),
      ),
      child: Row(
        children: <Widget>[
          if (opens == null)
            box
          else
            FTappable(
              semanticsLabel: '$title, import',
              semanticsChecked: checked,
              semanticsButton: false,
              onPress: take == null ? null : toggle,
              child: box,
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 4, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 2,
                children: <Widget>[
                  Text(
                    title,
                    softWrap: true,
                    overflow: TextOverflow.visible,
                    style: TextStyle(color: checked ? null : muted),
                  ),
                  Text(
                    subtitle,
                    softWrap: true,
                    overflow: TextOverflow.visible,
                    style: theme.typography.body.xs.copyWith(
                      color: muted,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (opens != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AppIcon(
                open ?? false
                    ? FLucideIcons.chevronDown
                    : FLucideIcons.chevronRight,
                size: theme.typography.body.md.fontSize,
                color: muted,
              ),
            ),
        ],
      ),
    );
  }
}

/// What is new, a row for each kind: taken or left out as a whole, or opened
/// to choose inside.
class ImportKinds extends StatelessWidget {
  const ImportKinds({
    super.key,
    required this.cubit,
    required this.state,
    this.withAlike = false,
  });

  final ImportCubit cubit;
  final ImportState state;

  /// Whether a kind stands for what looks like something here too, before
  /// that is asked about.
  final bool withAlike;

  static bool shows(ImportState state) =>
      state.incoming.settings != null || state.merge.fresh.isNotEmpty;

  List<ImportItem> _alike(ImportKind kind) =>
      withAlike ? state.alikeOf(kind) : const [];

  @override
  Widget build(BuildContext context) => ItemCard(
    divider: .full,
    children: <FItemMixin>[
      for (final kind in ImportKind.values.reversed)
        if (state.freshOf(kind).isNotEmpty || _alike(kind).isNotEmpty)
          _kindRow(context, kind),
      if (state.incoming.settings != null)
        _CheckRow(
          taken: state.settings ? _Taken.all : _Taken.none,
          onTake: () => cubit.bringSettings(!state.settings),
          title: 'Settings',
          subtitle: state.settings
              ? "The backup's replace yours"
              : 'Yours stay as they are',
        ),
    ],
  );

  _CheckRow _kindRow(BuildContext context, ImportKind kind) {
    final fresh = state.freshOf(kind);
    final alike = _alike(kind);
    final items = [...fresh, ...alike];
    final taken = _takenOf(state, items);
    final locked = items.every(state.merge.needed.contains);
    final coming = [...fresh.where(state.comes)];
    final n = fresh.length;
    return _CheckRow(
      taken: taken,
      onTake: locked
          ? null
          : () => cubit.bring(items, bring: taken != _Taken.all),
      title: fresh.isEmpty
          ? '${countOf(kind, alike.length)} to check'
          : coming.isEmpty || coming.length == n
          ? countOf(kind, n, 'new ')
          : '${coming.length} of ${countOf(kind, n, 'new ')}',
      subtitle: [
        if (taken == _Taken.none)
          'Left out'
        else if (fresh.isEmpty)
          groupReason(kind, one: alike.length == 1)
        else if (locked)
          '${items.length == 1 ? 'Comes' : 'Come'} with ${_needing(kind)}'
        else
          _summary(context, kind, coming),
        if (fresh.isNotEmpty && alike.isNotEmpty && taken != _Taken.none)
          alike.length == 1
              ? '1 other to check'
              : '${alike.length} others to check',
      ].where((part) => part.isNotEmpty).join('. '),
      onOpen: fresh.isEmpty
          ? null
          : () => pushTo<void>(
              context,
              ImportItemsPage(cubit: cubit, kind: kind),
            ),
    );
  }

  /// What the needed ones of [kind] come with.
  String _needing(ImportKind kind) {
    final merge = state.merge;
    return kind == ImportKind.gym || merge.splits.isEmpty
        ? 'the workouts'
        : merge.sessions.isEmpty
        ? 'the splits'
        : 'the workouts and splits';
  }

  String _summary(
    BuildContext context,
    ImportKind kind,
    List<ImportItem> items,
  ) {
    if (items.isEmpty) return '';
    if (kind == ImportKind.workout) {
      final format = dateFormatOf(context);
      final dates = [for (final item in items) state.workoutOf(item).startTime]
        ..sort();
      final first = dayMonthYearLabel(dates.first, format);
      final last = dayMonthYearLabel(dates.last, format);
      return first == last ? first : '$first to $last';
    }
    final names = [for (final item in items) state.titleOf(item)];
    return names.length <= 3
        ? listed(names)
        : '${names.take(2).join(', ')} and ${names.length - 2} more';
  }
}

/// How far back workouts are imported. Shown when it makes a difference.
class ImportRange extends StatelessWidget {
  const ImportRange({super.key, required this.cubit, required this.state});

  final ImportCubit cubit;
  final ImportState state;

  @override
  Widget build(BuildContext context) {
    final items = [
      ...state.freshOf(ImportKind.workout),
      ...state.alikeOf(ImportKind.workout),
    ];
    final now = DateTime.now();
    final starts = [
      (null, 'Everything'),
      (DateTime(now.year), 'This year'),
      (DateTime(now.year, now.month - 3, now.day), '3 months'),
    ];
    List<ImportItem> since(DateTime? start) => start == null
        ? items
        : [
            for (final item in items)
              if (!state.workoutOf(item).startTime.isBefore(start)) item,
          ];
    // One that takes as much as the one before says nothing.
    final ranges = <(List<ImportItem>, String)>[];
    for (final (start, label) in starts) {
      final range = since(start);
      if (range.isEmpty) continue;
      if (ranges.isEmpty || range.length < ranges.last.$1.length) {
        ranges.add((range, label));
      }
    }
    if (ranges.length < 2) return const SizedBox.shrink();
    final coming = items.where(state.comes).toSet();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SegmentedControl<int>(
        segments: [
          for (final (i, (_, label)) in ranges.indexed)
            Segment(i, label, semantics: 'Workouts: $label'),
        ],
        // Months chosen by hand are none of these.
        value: ranges.indexWhere(
          (range) =>
              range.$1.length == coming.length &&
              range.$1.every(coming.contains),
        ),
        onChange: (i) => cubit.bringOnly(items, ranges[i].$1.toSet()),
      ),
    );
  }
}

/// What is new of one kind, each to take or leave out; workouts by month.
class ImportItemsPage extends StatefulWidget {
  const ImportItemsPage({super.key, required this.cubit, required this.kind});

  final ImportCubit cubit;
  final ImportKind kind;

  @override
  State<ImportItemsPage> createState() => _ImportItemsPageState();
}

class _ImportItemsPageState extends State<ImportItemsPage> {
  final _open = <(int year, int month)>{};

  /// How many sets or workouts of the file each exercise or gym has.
  late final Map<int, int> _uses = _countUses();

  Map<int, int> _countUses() {
    final uses = <int, int>{};
    for (final session in widget.cubit.state.incoming.sessions) {
      switch (widget.kind) {
        case ImportKind.exercise:
          for (final set in session.sets) {
            uses[set.exerciseId] = (uses[set.exerciseId] ?? 0) + 1;
          }
        case ImportKind.gym:
          if (session.gymId case final id?) uses[id] = (uses[id] ?? 0) + 1;
        case ImportKind.split || ImportKind.workout:
          return uses;
      }
    }
    return uses;
  }

  FItemMixin _row(BuildContext context, ImportState state, ImportItem item) {
    final comes = state.comes(item);
    return _CheckRow(
      taken: comes ? _Taken.all : _Taken.none,
      onTake: state.merge.needed.contains(item)
          ? null
          : () => widget.cubit.bring([item], bring: !comes),
      title: item.kind == ImportKind.workout
          ? dateTimeLabel(
              state.workoutOf(item).startTime,
              dateFormatOf(context),
            )
          : state.titleOf(item),
      subtitle: switch (item.kind) {
        ImportKind.workout =>
          '${state.titleOf(item)}, '
              '${plural('set', state.workoutOf(item).sets.length)}',
        ImportKind.split => plural('day', state.daysOf(item)),
        ImportKind.exercise => plural('set', _uses[item.id] ?? 0),
        ImportKind.gym => plural('workout', _uses[item.id] ?? 0),
      },
    );
  }

  /// A month with a box for all of it, over its workouts once it is open.
  Widget _month(
    BuildContext context,
    ImportState state,
    (int, int) month,
    List<ImportItem> items,
  ) {
    final taken = _takenOf(state, items);
    final open = _open.contains(month);
    final n = items.where(state.comes).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ItemCard(
          children: [
            _CheckRow(
              taken: taken,
              onTake: () =>
                  widget.cubit.bring(items, bring: taken != _Taken.all),
              title: monthLabel(month.$1, month.$2),
              subtitle: taken == _Taken.some
                  ? '$n of ${plural('workout', items.length)}'
                  : plural('workout', items.length),
              onOpen: () =>
                  setState(() => open ? _open.remove(month) : _open.add(month)),
              open: open,
            ),
          ],
        ),
        AnimatedReveal(
          child: open
              ? Padding(
                  padding: const EdgeInsets.only(top: 8, left: 16),
                  child: ItemCard(
                    divider: .full,
                    children: [
                      for (final item in items) _row(context, state, item),
                    ],
                  ),
                )
              : null,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<ImportCubit, ImportState>(
    bloc: widget.cubit,
    builder: (context, state) {
      final items = state.freshOf(widget.kind);
      final months = <(int, int), List<ImportItem>>{};
      if (widget.kind == ImportKind.workout) {
        items.sort(
          (a, b) => state
              .workoutOf(b)
              .startTime
              .compareTo(state.workoutOf(a).startTime),
        );
        for (final item in items) {
          final start = state.workoutOf(item).startTime;
          (months[(start.year, start.month)] ??= []).add(item);
        }
      }
      final groups = months.entries.toList();
      final needed = items.where(state.merge.needed.contains).length;
      return CustomScrollView(
        slivers: <Widget>[
          CustomAppBar(context, title: 'New ${widget.kind.name}s'),
          if (needed > 0)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              sliver: SliverToBoxAdapter(
                child: MaxWidth(
                  child: Text(
                    needed == items.length
                        ? 'What you import uses all of them, so they come '
                              'with it.'
                        : 'What you import uses some of them, so those come '
                              'with it.',
                    style: context.theme.typography.body.sm.copyWith(
                      color: context.theme.colors.mutedForeground,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            // A card each, so that only those in view are built.
            sliver: SliverList.separated(
              itemCount: groups.isEmpty ? items.length : groups.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) => MaxWidth(
                child: groups.isEmpty
                    ? ItemCard(children: [_row(context, state, items[i])])
                    : _month(context, state, groups[i].key, groups[i].value),
              ),
            ),
          ),
        ],
      );
    },
  );
}
