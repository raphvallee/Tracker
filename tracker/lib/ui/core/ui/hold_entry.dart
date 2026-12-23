import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/core/ui/decimal_input_formatter.dart';
import 'package:tracker/ui/core/ui/number_keypad.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/utils/decimal_input.dart';
import 'package:tracker/utils/duration_input.dart';

/// The parts a timed set (a plank) is entered with, in a workout and in
/// Edit workout: its time as one big number, the round steppers beside it
/// and the weight added to it.
///
/// Both values are drawn as text, with the field that types them unseen on
/// top: what is drawn can then have a size of its own, grey digits and a
/// plus sign.

/// The big number of a timed set.
TextStyle holdNumberStyle(BuildContext context, double size, {Color? color}) =>
    context.theme.typography.body.xl.copyWith(
      fontSize: size,
      height: 1.1,
      fontWeight: FontWeight.w700,
      letterSpacing: size > 30 ? -0.03 * size : 0,
      color: color ?? context.theme.colors.foreground,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// A time as a number that is typed over: grey [hint] while empty, and while
/// it is typed the digits still missing stay grey ("0:05" in "0:" and "05").
class HoldTimeField extends StatelessWidget {
  const HoldTimeField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.size,
    required this.accent,
    required this.onChanged,
    this.enabled = true,
    this.color,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueListenable<String> hint;

  /// The number's font size.
  final double size;

  /// The line under the number while it is typed in.
  final Color accent;
  final VoidCallback onChanged;

  /// Takes taps; a folded row opens first.
  final bool enabled;

  /// The number's color; the foreground's without.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final muted = context.theme.colors.mutedForeground;
    return _UnseenField(
      fieldKey: fieldKey,
      controller: controller,
      focusNode: focusNode,
      formatter: const DurationInputFormatter(),
      label: 'Time held',
      enabled: enabled,
      onChanged: onChanged,
      child: ListenableBuilder(
        listenable: Listenable.merge([controller, focusNode, hint]),
        builder: (context, _) {
          final text = controller.text;
          final focused = focusNode.hasFocus;
          final zeros = !focused || text.isEmpty
              ? 0
              : text.indexOf(RegExp('[1-9]')).clamp(0, text.length);
          final grey = TextStyle(color: muted.withValues(alpha: 0.7));
          return DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: focused ? accent : const Color(0x00000000),
                  width: 3,
                ),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                text.isEmpty
                    ? TextSpan(text: hint.value, style: grey)
                    : TextSpan(
                        children: <InlineSpan>[
                          TextSpan(text: text.substring(0, zeros), style: grey),
                          TextSpan(text: text.substring(zeros)),
                        ],
                      ),
                maxLines: 1,
                style: holdNumberStyle(context, size, color: color),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The weight added to a timed set: a quiet "Add weight" until there is one,
/// then a "+10 kg" pill. A tap types it.
class AddedWeightField extends StatelessWidget {
  const AddedWeightField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.accent,
    required this.onChanged,
    this.ghost,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;

  /// The pill's outline while it is typed in.
  final Color accent;
  final VoidCallback onChanged;

  /// The weight it takes while empty, in the shown unit.
  final double? ghost;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final unit = weightUnitOf(context).symbol;
    return _UnseenField(
      fieldKey: fieldKey,
      controller: controller,
      focusNode: focusNode,
      formatter: DecimalInputFormatter(allowNegative: true),
      label: 'Added weight',
      onChanged: onChanged,
      child: ListenableBuilder(
        listenable: Listenable.merge([controller, focusNode]),
        builder: (context, _) {
          final text = controller.text;
          final focused = focusNode.hasFocus;
          final ghost = this.ghost ?? 0;
          final typed = parseDecimal(text, allowNegative: true);
          String signed(String value) =>
              '${value.startsWith('-') ? '' : '+'}$value $unit';
          final none = typed == 0 || (typed == null && ghost == 0);
          final label = focused
              ? (text.isEmpty
                    ? (ghost == 0 ? '0 $unit' : signed(formatDecimal(ghost)))
                    : signed(text))
              : none
              ? (ghost == 0 ? 'Add weight' : 'No weight')
              : signed(formatDecimal(typed ?? ghost));
          final quiet = text.isEmpty || (!focused && none);
          return Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: none && !focused ? null : colors.muted,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: focused ? accent : const Color(0x00000000),
                width: 2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (none && !focused && ghost == 0) ...[
                  Icon(
                    FLucideIcons.plus,
                    size: 14,
                    color: colors.mutedForeground,
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  maxLines: 1,
                  style: theme.typography.body.xs.copyWith(
                    fontWeight: FontWeight.w600,
                    color: quiet ? colors.mutedForeground : colors.foreground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// [child] with the field that types it on top, unseen.
class _UnseenField extends StatelessWidget {
  const _UnseenField({
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.formatter,
    required this.label,
    required this.onChanged,
    required this.child,
    this.enabled = true,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final TextInputFormatter formatter;

  /// What the value is, for screen readers.
  final String label;
  final VoidCallback onChanged;
  final Widget child;
  final bool enabled;

  static const _clear = Color(0x00000000);

  @override
  Widget build(BuildContext context) => Stack(
    children: <Widget>[
      ExcludeSemantics(child: child),
      Positioned.fill(
        child: IgnorePointer(
          ignoring: !enabled,
          child: Semantics(
            label: label,
            child: TextField(
              key: fieldKey,
              controller: controller,
              focusNode: focusNode,
              keyboardType: TextInputType.none,
              inputFormatters: [formatter],
              expands: true,
              maxLines: null,
              style: const TextStyle(color: _clear, fontSize: 14),
              cursorColor: _clear,
              showCursor: false,
              // Inside a swipe-to-delete row: a swipe never drags a
              // selection instead.
              enableInteractiveSelection: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => focusNode.unfocus(),
              onChanged: (_) => onChanged(),
              // The page scrolls the whole row clear of the keypad.
              scrollPadding: EdgeInsets.zero,
              decoration: const InputDecoration.collapsed(hintText: ''),
            ),
          ),
        ),
      ),
    ],
  );
}

/// The round buttons beside a hold's time: five seconds less or more. A
/// hold repeats.
class HoldStepButton extends StatefulWidget {
  const HoldStepButton({
    super.key,
    required this.direction,
    required this.onStep,
  });

  final int direction;

  /// Called with [direction].
  final ValueChanged<int> onStep;

  @override
  State<HoldStepButton> createState() => _HoldStepButtonState();
}

class _HoldStepButtonState extends State<HoldStepButton> {
  Timer? _repeat;

  void _step() => widget.onStep(widget.direction);

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final more = widget.direction > 0;
    final seconds = KeypadSteps.holdStep.toInt();
    return Semantics(
      button: true,
      label: '$seconds seconds ${more ? 'more' : 'less'}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _step,
        onLongPressStart: (_) {
          _stop();
          _repeat = Timer.periodic(
            const Duration(milliseconds: 120),
            (_) => _step(),
          );
        },
        onLongPressEnd: (_) => _stop(),
        onLongPressCancel: _stop,
        child: Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: theme.colors.border),
          ),
          child: Text(
            '${more ? '+' : '\u2212'}$seconds s',
            maxLines: 1,
            style: theme.typography.body.xs.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
