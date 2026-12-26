import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/step_button.dart';

/// Picks a rest: 15 seconds a tap from 0:15 to 10:00 (hold to keep going),
/// or one of the usual rests in one tap.
class RestPicker extends StatefulWidget {
  const RestPicker({super.key, required this.seconds, required this.onChange});

  final int seconds;
  final ValueChanged<int> onChange;

  @override
  State<RestPicker> createState() => _RestPickerState();
}

class _RestPickerState extends State<RestPicker> {
  void _step(int direction) {
    final next = clampRest(widget.seconds + direction * restStepSeconds);
    if (next != widget.seconds) Haptics.tick();
    widget.onChange(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _value(context),
        const SizedBox(height: 6),
        Text(
          '15 s a tap. Hold to keep going.',
          textAlign: TextAlign.center,
          style: theme.typography.body.xs.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 14),
        SegmentedControl<int>(
          value: widget.seconds,
          onChange: widget.onChange,
          segments: [
            for (final preset in restPresets)
              Segment(
                preset,
                restLabel(preset),
                semantics: 'Rest ${restLabel(preset)}',
              ),
          ],
        ),
      ],
    );
  }

  Widget _value(BuildContext context) {
    final theme = context.theme;
    Widget stepper(int direction) => StepButton(
      what: 'rest',
      direction: direction,
      onStep: _step,
      drawnSize: const Size(52, 56),
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colors.border),
      ),
      child: Row(
        children: <Widget>[
          stepper(-1),
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: 'Rest ${restLabel(widget.seconds)}',
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      restLabel(widget.seconds),
                      style: theme.typography.body.xl.copyWith(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'min:sec',
                      style: theme.typography.body.xs3.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          stepper(1),
        ],
      ),
    );
  }
}
