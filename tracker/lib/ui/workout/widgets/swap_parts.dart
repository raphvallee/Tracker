import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/dashed_outline.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';
import 'package:tracker/ui/core/ui/segmented.dart';

// What swapping an exercise is drawn with, in every swap style. These only
// draw: what they show and do is passed in, so Settings can preview the
// real thing.

/// The icon of a swap, and of an exercise the gym does not have.
const IconData swapIcon = FLucideIcons.arrowRightLeft;
const IconData missingIcon = FLucideIcons.ban;

/// One exercise to choose, with [detail] (last time's top set) under it.
/// [selected] is null when a tap starts it at once.
class ExerciseOption extends StatelessWidget {
  const ExerciseOption({
    super.key,
    required this.title,
    required this.detail,
    this.taken = false,
    required this.selected,
    required this.onPress,
  });

  final String title;
  final Widget detail;

  /// On another row of this workout already.
  final bool taken;
  final bool? selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final on = selected ?? false;
    return FTappable(
      selected: on,
      onPress: taken ? null : onPress,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.state),
        curve: Motion.enter,
        // The outline grows inward: what is inside stays in place.
        padding: EdgeInsets.all(on ? 11 : 12),
        decoration: BoxDecoration(
          color: theme.colors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: on ? theme.colors.primary : theme.colors.border,
            width: on ? 2 : 1,
          ),
        ),
        child: Row(
          children: <Widget>[
            if (selected != null) ...[
              _Radio(on: on, off: taken),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.typography.body.sm.copyWith(
                      fontWeight: FontWeight.w600,
                      color: taken ? theme.colors.mutedForeground : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  DefaultTextStyle.merge(style: _muted(context), child: detail),
                ],
              ),
            ),
            if (selected == null && !taken) ...[
              const SizedBox(width: 8),
              Icon(
                FLucideIcons.chevronRight,
                size: 18,
                color: theme.colors.mutedForeground,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Radio extends StatelessWidget {
  const _Radio({required this.on, required this.off});

  final bool on;

  /// Cannot be picked.
  final bool off;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return AnimatedContainer(
      duration: Motion.of(context, Motion.state),
      curve: Motion.enter,
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: on
              ? colors.primary
              : colors.mutedForeground.withValues(alpha: off ? 0.3 : 0.7),
          width: on ? 6 : 1.5,
        ),
      ),
    );
  }
}

/// What the choice is for: the movement's figure beside [title] and its
/// [details].
class SwapHeader extends StatelessWidget {
  const SwapHeader({
    super.key,
    required this.pattern,
    required this.title,
    required this.details,
  });

  final MovementPattern? pattern;
  final String title;
  final List<String> details;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      if (pattern case final pattern?) ...[
        MovementFigure(pattern, size: 88),
        const SizedBox(width: 16),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              style: context.theme.typography.body.xl.copyWith(
                fontWeight: FontWeight.w700,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 4),
            for (final detail in details) Text(detail, style: _muted(context)),
          ],
        ),
      ),
    ],
  );
}

/// An exercise in a list that is not going to be done as planned, in a
/// dashed outline: struck through over [reason], with a button to replace
/// it. With [options] the row is open and the choice is made right in it.
class MissingExerciseRow extends StatelessWidget {
  const MissingExerciseRow({
    super.key,
    required this.name,
    required this.reason,
    this.leadingWidth = 24,
    this.onReplace,
    this.options,
  });

  final String name;
  final String reason;

  /// As wide as the other rows' numbers.
  final double leadingWidth;

  /// Null leaves the button out: the row only says so.
  final VoidCallback? onReplace;
  final Widget? options;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final open = options != null;
    return _Dashed(
      onPress: open ? null : onReplace,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: leadingWidth,
                child: Icon(
                  missingIcon,
                  size: 18,
                  color: theme.colors.mutedForeground,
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
                        color: theme.colors.mutedForeground,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(reason, style: theme.typography.body.xs),
                  ],
                ),
              ),
              AnimatedReveal(
                axis: Axis.horizontal,
                child: open || onReplace == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: _RowButton(
                          label: 'Replace',
                          onPress: onReplace!,
                        ),
                      ),
              ),
            ],
          ),
          AnimatedReveal(
            child: open
                ? Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: options,
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// The exercise that takes the place of one the gym does not have, before
/// the workout starts: starting takes it on, [onChange] picks another.
class SuggestedSwapRow extends StatelessWidget {
  const SuggestedSwapRow({
    super.key,
    required this.name,
    required this.insteadOf,
    this.leadingWidth = 24,
    required this.onChange,
  });

  final String name;
  final String insteadOf;
  final double leadingWidth;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return _Dashed(
      onPress: onChange,
      child: Row(
        children: <Widget>[
          SizedBox(
            width: leadingWidth,
            child: Icon(
              swapIcon,
              size: 18,
              color: theme.colors.mutedForeground,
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
                Text('$insteadOf is not here', style: _muted(context)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _RowButton(label: 'Change', onPress: onChange),
        ],
      ),
    );
  }
}

class _RowButton extends StatelessWidget {
  const _RowButton({required this.label, required this.onPress});

  final String label;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => FButton(
    variant: .outline,
    size: .sm,
    mainAxisSize: .min,
    onPress: onPress,
    child: Text(label),
  );
}

class _Dashed extends StatelessWidget {
  const _Dashed({required this.onPress, required this.child});

  final VoidCallback? onPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: CustomPaint(
        foregroundPainter: DashedOutline(
          color: colors.mutedForeground.withValues(alpha: 0.6),
          radius: 12,
          width: 1.5,
        ),
        child: FTappable(
          onPress: onPress,
          child: Container(
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// One line on an exercise's page about its place in the workout: what it
/// replaces, or that the gym does not have it, with what to do about it.
class SwapNotice extends StatelessWidget {
  const SwapNotice({
    super.key,
    required this.icon,
    required this.text,
    this.action,
    this.onPress,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return FTappable(
      onPress: onPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 15, color: theme.colors.mutedForeground),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: theme.typography.body.xs)),
            if (action case final action? when onPress != null) ...[
              const SizedBox(width: 12),
              Text(
                action,
                style: theme.typography.body.xs.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What is about this gym on an exercise's page (`SwapStyle.list`): how its
/// machine is set up ([setup], for a machine), and whether it can be used.
/// Without [onMissing] (a workout at no gym) it can only be taken.
class GymExerciseCard extends StatelessWidget {
  const GymExerciseCard({
    super.key,
    this.setup,
    required this.onTaken,
    this.onMissing,
  });

  final Widget? setup;
  final VoidCallback onTaken;
  final VoidCallback? onMissing;

  @override
  Widget build(BuildContext context) {
    final border = context.theme.colors.border;
    Widget button(String label, VoidCallback onPress) => Expanded(
      child: FButton(
        variant: .outline,
        size: .sm,
        onPress: onPress,
        child: Flexible(
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (setup case final setup?)
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: border)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 3,
                ),
                child: setup,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: <Widget>[
                button('It is taken', onTaken),
                if (onMissing case final onMissing?) ...[
                  const SizedBox(width: 8),
                  button('Not at this gym', onMissing),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _reasons = <Segment<bool>>[
  Segment(false, 'Just this workout'),
  Segment(true, 'Not at this gym'),
];

/// The swap sheet's inside (`SwapStyle.sheet`): why [name] is swapped, when
/// there is a gym to remember it ([gymName]), over the [options].
class SwapSheetContent extends StatelessWidget {
  const SwapSheetContent({
    super.key,
    required this.name,
    required this.gymName,
    required this.notAtGym,
    required this.onNotAtGym,
    required this.options,
  });

  final String name;
  final String? gymName;
  final bool notAtGym;
  final ValueChanged<bool> onNotAtGym;
  final Widget options;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Text(
        'Swap $name',
        style: context.theme.typography.body.lg.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 12),
      if (gymName case final gymName?) ...[
        Segmented<bool>(
          segments: _reasons,
          value: notAtGym,
          onChange: onNotAtGym,
        ),
        const SizedBox(height: 6),
        // Both notes keep the taller one's room: the list under them stays
        // put when the reason changes.
        Stack(
          children: <Widget>[
            for (final reason in const [false, true])
              AnimatedOpacity(
                duration: Motion.of(context, Motion.label),
                opacity: reason == notAtGym ? 1 : 0,
                child: ExcludeSemantics(
                  excluding: reason != notAtGym,
                  child: Text(
                    reason
                        ? '$gymName remembers. Your split stays the same at '
                              'other gyms.'
                        : 'For a machine that is taken. Next time it is '
                              'planned as usual.',
                    style: _muted(context),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      options,
    ],
  );
}

/// An open row's options over its two ways on.
class RowSwapLayout extends StatelessWidget {
  const RowSwapLayout({
    super.key,
    required this.options,
    required this.missing,
    required this.onMore,
    required this.onKeep,
  });

  final Widget options;
  final bool missing;
  final VoidCallback onMore;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      options,
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: <Widget>[
          FButton(
            variant: .ghost,
            size: .sm,
            mainAxisSize: .min,
            onPress: onMore,
            child: const Text('More exercises'),
          ),
          FButton(
            variant: .ghost,
            size: .sm,
            mainAxisSize: .min,
            onPress: onKeep,
            child: Text(missing ? 'It is here' : 'Keep it'),
          ),
        ],
      ),
    ],
  );
}

TextStyle _muted(BuildContext context) => context.theme.typography.body.xs
    .copyWith(color: context.theme.colors.mutedForeground);
