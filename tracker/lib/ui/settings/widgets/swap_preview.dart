import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/domain/models/swap_style.dart';
import 'package:tracker/ui/core/ui/accent_button.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/settings/widgets/preview_frame.dart';
import 'package:tracker/ui/workout/widgets/swap_parts.dart';
import 'package:tracker/ui/workout/widgets/workout_dock.dart';

/// The moments a swap style differs in.
enum SwapMoment {
  /// The exercise's page, where a swap starts.
  machine,

  /// Choosing what to do instead.
  replacement,

  /// Back at the gym that does not have the exercise.
  nextVisit,
}

/// A workout in small at one [moment] of a swap, the way [style] does it.
/// Drawn with the workout's own rows, cards and sheet, on a made-up day.
class SwapPreview extends StatelessWidget {
  const SwapPreview({
    super.key,
    required this.style,
    required this.moment,
    required this.gymName,
  });

  final SwapStyle style;
  final SwapMoment moment;
  final String gymName;

  static const _zoom = 0.72;
  static const _name = 'Machine Chest Press';
  static const _instead = 'Bench Press';

  @override
  Widget build(BuildContext context) {
    // Leaves room for the styles to pick from under it on a small phone.
    final height = (MediaQuery.sizeOf(context).height / 2).clamp(290.0, 380.0);
    return PreviewFrame(
      label: 'A workout where an exercise is swapped',
      zoom: _zoom,
      height: height / _zoom,
      color: context.theme.colors.background,
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.state),
        switchInCurve: const Interval(0.3, 1, curve: Curves.easeOut),
        switchOutCurve: const Interval(0.7, 1),
        child: SizedBox.expand(
          key: ValueKey((style, moment)),
          child: switch (moment) {
            SwapMoment.machine => _machine(context),
            SwapMoment.replacement => _replacement(context),
            SwapMoment.nextVisit => _nextVisit(context),
          },
        ),
      ),
    );
  }

  Widget _machine(BuildContext context) {
    const setup = SwapNotice(
      icon: FLucideIcons.slidersHorizontal,
      text: 'Seat 4, back pad 2',
    );
    final page = _Page(
      title: _name,
      trailing: [
        if (style == SwapStyle.sheet)
          AppIconButton(icon: swapIcon, tooltip: '', onPress: _nothing),
        const AppIconButton(
          icon: FLucideIcons.ellipsis,
          tooltip: '',
          onPress: _nothing,
        ),
      ],
      dock: const AccentButton(
        large: true,
        prefix: FLucideIcons.check,
        label: 'Log set 1',
        onPress: _nothing,
      ),
      children: <Widget>[
        if (style == SwapStyle.list)
          const GymExerciseCard(
            setup: setup,
            onTaken: _nothing,
            onMissing: _nothing,
          )
        else
          setup,
        const SizedBox(height: 10),
        for (var set = 1; set <= 3; set++) _SetLine(set: set),
      ],
    );
    if (style != SwapStyle.menu) return page;
    final red = context.theme.colors.destructive;
    return Stack(
      children: <Widget>[
        page,
        Positioned(
          top: 54,
          right: 12,
          width: 250,
          child: ItemCard(
            divider: .full,
            children: <FItem>[
              FItem(
                prefix: const Icon(swapIcon),
                title: const Text('Swap for this workout'),
              ),
              FItem(
                prefix: const Icon(missingIcon),
                title: Text('Not at $gymName'),
              ),
              FItem(
                prefix: Icon(FLucideIcons.trash2, color: red),
                title: Text(
                  'Remove from workout',
                  style: TextStyle(color: red),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _replacement(BuildContext context) {
    const use = AccentButton(
      large: true,
      label: 'Use $_instead',
      onPress: _nothing,
    );
    switch (style) {
      case SwapStyle.menu:
        return _Page(
          title: 'Choose an exercise',
          dock: use,
          children: <Widget>[
            const SwapHeader(
              pattern: MovementPattern.chestPress,
              title: 'Chest press',
              details: ['Replaces $_name', '3 sets of 8-12 reps'],
            ),
            const SizedBox(height: 14),
            _options(context),
          ],
        );
      case SwapStyle.sheet:
        return _Sheet(
          page: _machine(context),
          footer: use,
          child: SwapSheetContent(
            name: _name,
            gymName: gymName,
            notAtGym: true,
            onNotAtGym: (_) {},
            options: _options(context),
          ),
        );
      case SwapStyle.list:
        return _Page(
          title: 'Push',
          back: false,
          dock: use,
          children: <Widget>[
            MissingExerciseRow(
              name: _name,
              reason: 'Not at $gymName, do this instead:',
              options: RowSwapLayout(
                options: _options(context),
                missing: true,
                onMore: _nothing,
                onKeep: _nothing,
              ),
            ),
            ..._others(context),
          ],
        );
    }
  }

  Widget _nextVisit(BuildContext context) {
    switch (style) {
      case SwapStyle.menu:
        return _Page(
          title: 'Push',
          back: false,
          dock: const AccentButton(
            large: true,
            label: 'Replace $_name',
            onPress: _nothing,
          ),
          children: <Widget>[
            MissingExerciseRow(
              name: _name,
              reason: 'Not at $gymName',
              onReplace: _nothing,
            ),
            ..._others(context),
          ],
        );
      case SwapStyle.sheet:
        return _Page(
          title: 'Push',
          back: false,
          dock: const AccentButton(
            large: true,
            prefix: FLucideIcons.play,
            label: 'Start Push',
            onPress: _nothing,
          ),
          children: <Widget>[
            const SuggestedSwapRow(
              name: _instead,
              insteadOf: _name,
              onChange: _nothing,
            ),
            ..._others(context),
          ],
        );
      case SwapStyle.list:
        return _Sheet(
          page: _Page(
            title: 'Push',
            back: false,
            children: <Widget>[
              MissingExerciseRow(name: _name, reason: 'Not at $gymName'),
              ..._others(context),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Training at',
                style: context.theme.typography.body.lg.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              ItemCard(
                divider: .full,
                children: <FItem>[
                  FItem(
                    prefix: const Icon(FLucideIcons.house),
                    title: Text(gymName),
                    subtitle: wrappingText('Home gym. No $_name'),
                    selected: true,
                  ),
                  FItem(
                    prefix: const Icon(FLucideIcons.dumbbell),
                    title: const Text('Another gym'),
                  ),
                ],
              ),
            ],
          ),
        );
    }
  }

  Widget _options(BuildContext context) => Column(
    children: <Widget>[
      for (final (i, (name, kilograms)) in const [
        (_instead, 80.0),
        ('Incline Bench Press', 60.0),
        ('Dips', null),
      ].indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ExerciseOption(
            title: name,
            selected: i == 0,
            onPress: _nothing,
            detail: Text(
              kilograms == null
                  ? 'Not done yet'
                  : 'Last ${formatWeight(context, kilograms)} × 8, 3 days ago',
            ),
          ),
        ),
    ],
  );

  /// The day's other exercises, as the workout lists them.
  List<Widget> _others(BuildContext context) {
    final theme = context.theme;
    final muted = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
    );
    return [
      for (final (i, (name, kilograms)) in const [
        ('Overhead Press', 42.5),
        ('Triceps Pushdown', 30.0),
      ].indexed)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.colors.border)),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 24,
                child: Text(
                  '${i + 2}',
                  textAlign: TextAlign.center,
                  style: muted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      style: theme.typography.body.sm.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Last ${formatWeight(context, kilograms)} × 10',
                      style: muted,
                    ),
                  ],
                ),
              ),
              Text('3 × 8-12', style: muted),
            ],
          ),
        ),
    ];
  }
}

void _nothing() {}

/// A workout page: its header, the top of its content and its dock.
class _Page extends StatelessWidget {
  const _Page({
    required this.title,
    this.back = true,
    this.trailing = const [],
    this.dock,
    required this.children,
  });

  final String title;
  final bool back;
  final List<Widget> trailing;
  final Widget? dock;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    children: <Widget>[
      SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: Row(
            children: <Widget>[
              if (back) ...[
                const Icon(FLucideIcons.chevronLeft, size: 18),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.theme.typography.body.xl.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ...trailing,
            ],
          ),
        ),
      ),
      // What does not fit is cut off.
      Expanded(
        child: SingleChildScrollView(
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
      if (dock case final dock?) WorkoutDock(child: dock),
    ],
  );
}

/// A sheet open over [page].
class _Sheet extends StatelessWidget {
  const _Sheet({required this.page, this.footer, required this.child});

  final Widget page;
  final Widget? footer;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: <Widget>[
      page,
      const ColoredBox(color: Color(0x33000000)),
      Align(
        alignment: Alignment.bottomCenter,
        child: SheetSurface(
          scrollable: true,
          footerLine: false,
          footer: footer,
          child: child,
        ),
      ),
    ],
  );
}

/// A set waiting to be logged.
class _SetLine extends StatelessWidget {
  const _SetLine({required this.set});

  final int set;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final value = theme.typography.body.sm.copyWith(
      fontWeight: FontWeight.w600,
      color: theme.colors.mutedForeground,
    );
    return Container(
      height: 52,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colors.border),
      ),
      child: Row(
        children: <Widget>[
          Text('$set', style: theme.typography.body.sm),
          Expanded(
            child: Text(
              '${formatWeight(context, 55)}   ×   10',
              textAlign: TextAlign.center,
              style: value,
            ),
          ),
        ],
      ),
    );
  }
}
