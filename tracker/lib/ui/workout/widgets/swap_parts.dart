import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/movement_pattern.dart';
import 'package:tracker/ui/core/ui/dashed_outline.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/movement_figure.dart';

// What swapping an exercise is drawn with. These only draw: what they show
// and do is passed in.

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
/// it.
class MissingExerciseRow extends StatelessWidget {
  const MissingExerciseRow({
    super.key,
    required this.name,
    required this.reason,
    this.leadingWidth = 24,
    this.onReplace,
  });

  final String name;
  final String reason;

  /// As wide as the other rows' numbers.
  final double leadingWidth;

  /// Null leaves the button out: the row only says so.
  final VoidCallback? onReplace;

  /// The room around its outline.
  static const room = EdgeInsets.symmetric(vertical: 6);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return _Dashed(
      onPress: onReplace,
      child: Row(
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
          if (onReplace case final replace?)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: _RowButton(label: 'Replace', onPress: replace),
            ),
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
      padding: MissingExerciseRow.room,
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

TextStyle _muted(BuildContext context) => context.theme.typography.body.xs
    .copyWith(color: context.theme.colors.mutedForeground);
