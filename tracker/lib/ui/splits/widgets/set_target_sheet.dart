import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/hold_time.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/number_keypad.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/slide_up_panel.dart';
import 'package:tracker/ui/core/ui/step_button.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/utils/duration_input.dart';
import 'package:tracker/utils/form_validators.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// What the set target sheet hands back: a new target (for this set, or
/// every set of its type), or a request to delete the set.
class SetTargetResult {
  const SetTargetResult(this.target, {this.applyToAll = false})
    : delete = false;

  const SetTargetResult.delete()
    : target = null,
      applyToAll = false,
      delete = true;

  final SetTarget? target;
  final bool applyToAll;
  final bool delete;
}

/// Edits the planned set at [index] of an exercise's [sets]: fixed reps or
/// a range, nudged with steppers or typed with the chosen number entry, how
/// to do it and whether it is a warm-up ([allowInstructions] and
/// [allowWarmup] false hide those).
/// Only Done keeps the edit.
Future<SetTargetResult?> showSetTargetSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<SetTarget> sets,
  required int index,
  bool allowWarmup = true,
  bool allowInstructions = true,
  bool timed = false,
}) {
  final settings = SettingsCubit.maybeOf(context)?.state ?? SettingsState();
  return showFSheet<SetTargetResult>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.9,
    builder: builtOnce(
      (_) => _SetTargetSheet(
        title: title,
        subtitle: subtitle,
        sets: sets,
        index: index,
        allowWarmup: allowWarmup,
        allowInstructions: allowInstructions,
        timed: timed,
        entry: settings.numberEntry,
        defaultRangeMax: settings.defaultRepRangeMax,
      ),
    ),
  );
}

enum _Bound { min, max }

class _SetTargetSheet extends StatefulWidget {
  const _SetTargetSheet({
    required this.title,
    required this.subtitle,
    required this.sets,
    required this.index,
    required this.allowWarmup,
    required this.allowInstructions,
    required this.timed,
    required this.entry,
    required this.defaultRangeMax,
  });

  final String title;
  final String subtitle;
  final List<SetTarget> sets;
  final int index;
  final bool allowWarmup;
  final bool allowInstructions;

  /// The exercise is held for a time: the target is seconds, typed and
  /// shown as "0:45".
  final bool timed;
  final NumberEntry entry;
  final int defaultRangeMax;

  SetTarget get target => sets[index];

  @override
  State<_SetTargetSheet> createState() => _SetTargetSheetState();
}

class _SetTargetSheetState extends State<_SetTargetSheet> {
  late bool _range = widget.target.isRange;
  late final _min = TextEditingController(text: _textOf(widget.target.minReps));
  late final _max = TextEditingController(
    text: _textOf(widget.target.maxReps ?? _rangeMaxFor(widget.target.minReps)),
  );

  late final _instructions = TextEditingController(
    text: widget.target.instructions,
  );

  /// A value as its field shows it: reps, or a time held.
  String _textOf(int value) => widget.timed ? holdLabel(value) : '$value';

  /// How the values are typed: a time always on the time keypad.
  NumberEntry get _entry =>
      widget.timed ? NumberEntry.keypadSteppers : widget.entry;

  /// How far a step goes: a rep, or five seconds.
  int get _stepSize => widget.timed ? KeypadSteps.holdStep.toInt() : 1;

  /// The most a field takes: reps, or seconds held.
  int get _most => widget.timed ? maxHoldTarget : maxRepTarget;
  final _minFocus = FocusNode();
  final _maxFocus = FocusNode();
  late bool _warmup = widget.target.warmup;
  bool _applyToAll = false;
  String? _error;

  /// The last valid range max, restored when switching back to a range.
  int? _rememberedMax;

  @override
  void initState() {
    super.initState();
    _minFocus.addListener(_onFocus);
    _maxFocus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    _instructions.dispose();
    _minFocus.dispose();
    _maxFocus.dispose();
    super.dispose();
  }

  void _onFocus() {
    for (final bound in _Bound.values) {
      if (_focusOf(bound).hasFocus) {
        final controller = _controllerOf(bound);
        controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: controller.text.length,
        );
      }
    }
    setState(() {});
  }

  TextEditingController _controllerOf(_Bound bound) =>
      bound == _Bound.min ? _min : _max;

  FocusNode _focusOf(_Bound bound) =>
      bound == _Bound.min ? _minFocus : _maxFocus;

  int? _valueOf(_Bound bound) {
    final text = _controllerOf(bound).text.trim();
    return widget.timed ? parseDuration(text)?.round() : int.tryParse(text);
  }

  bool _warmupAt(int i) => i == widget.index ? _warmup : widget.sets[i].warmup;

  /// The sets "Use for all" reaches: this one's type, once it is saved.
  int get _sameType => [
    for (var i = 0; i < widget.sets.length; i++)
      if (_warmupAt(i) == _warmup) i,
  ].length;

  String get _applyToAllLabel {
    final count = _sameType;
    final mixed = _sameType < widget.sets.length;
    if (!mixed) return 'Use for all $count sets';
    return _warmup
        ? 'Use for all $count warm-ups'
        : 'Use for all $count working sets';
  }

  int _rangeMaxFor(int min) {
    final remembered = _rememberedMax;
    if (remembered != null && remembered > min) return remembered;
    if (widget.timed) return min + 15;
    final fallback = widget.defaultRangeMax;
    return fallback > min ? fallback : min + 2;
  }

  void _setRange(bool range) {
    if (range == _range) return;
    final min = _valueOf(_Bound.min) ?? widget.target.minReps;
    setState(() {
      if (_range) {
        final max = _valueOf(_Bound.max);
        if (max != null && max > min) _rememberedMax = max;
      } else {
        _max.text = _textOf(_rangeMaxFor(min));
      }
      _range = range;
      _error = null;
    });
  }

  /// A step from the buttons beside the value, felt when it moved. The
  /// keypad's steppers tick themselves.
  void _pressStep(_Bound bound, int direction) {
    final controller = _controllerOf(bound);
    final before = controller.text;
    _step(bound, direction);
    if (controller.text != before) Haptics.tick();
  }

  void _step(_Bound bound, int direction) {
    final min = _valueOf(_Bound.min) ?? 1;
    final max = _valueOf(_Bound.max) ?? min + _stepSize;
    setState(() {
      _error = null;
      if (bound == _Bound.min) {
        final next = (min + direction * _stepSize).clamp(
          1,
          _range ? _most - _stepSize : _most,
        );
        _min.text = _textOf(next);
        // Keep a range a range: the max moves up with the min.
        if (_range && max <= next) {
          _max.text = _textOf(math.min(next + _stepSize, _most));
        }
      } else {
        _max.text = _textOf(
          // A min at the limit leaves no room above it.
          (max + direction * _stepSize).clamp(math.min(min + 1, _most), _most),
        );
      }
    });
    final controller = _controllerOf(bound);
    if (_entry.usesKeypad && _focusOf(bound).hasFocus) {
      // The next key typed starts the value over, as after focusing.
      controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: controller.text.length,
      );
    }
  }

  /// What [bound] is, for the steppers' names.
  String _repsNameOf(_Bound bound) =>
      bound == _Bound.max ? 'max reps' : (_range ? 'min reps' : 'reps');

  /// The keypad's steppers for [bound], in the number entries that have
  /// them.
  KeypadSteps? _keypadSteps(_Bound bound) {
    if (!_entry.usesKeypad) return null;
    final min = _valueOf(_Bound.min) ?? 1;
    final value = bound == _Bound.min ? min : _valueOf(_Bound.max) ?? min + 1;
    if (widget.timed) {
      return KeypadSteps.time(
        value: value.toDouble(),
        onStep: (direction) => _step(bound, direction),
      );
    }
    return KeypadSteps.reps(
      ruler: _entry == NumberEntry.keypadRuler,
      value: value.toDouble(),
      what: _repsNameOf(bound),
      onStep: (direction) => _step(bound, direction),
    );
  }

  void _onKey(_Bound bound, KeypadKey key, String digit) {
    switch (key) {
      case KeypadKey.next:
        if (bound == _Bound.min && _range) {
          _maxFocus.requestFocus();
        } else {
          FocusScope.of(context).unfocus();
        }
      case KeypadKey.hide:
        FocusScope.of(context).unfocus();
      case KeypadKey.digit:
      case KeypadKey.backspace:
      case KeypadKey.clear:
        final apply = widget.timed ? applyTimeKey : applyKeypadKey;
        apply(_controllerOf(bound), key, digit: digit);
        setState(() => _error = null);
      case KeypadKey.sign:
        return;
    }
  }

  SetTargetResult _resultOf(int min, int? max) => SetTargetResult(
    SetTarget(
      min,
      max,
    ).withWarmup(_warmup).withInstructions(_instructions.text),
    applyToAll: _applyToAll && _sameType > 1,
  );

  void _done() {
    final min = _valueOf(_Bound.min);
    final max = _range ? _valueOf(_Bound.max) : null;
    final check = widget.timed ? requiredDuration : requiredPlannedReps;
    final error = check(_min.text) ?? (_range ? check(_max.text) : null);
    if (min == null || error != null) {
      setState(() => _error = error);
      return;
    }
    if (_range && (max == null || max <= min)) {
      setState(
        () => _error = widget.timed
            ? 'The longest must be above the shortest.'
            : 'The max must be above the min.',
      );
      return;
    }
    Navigator.of(context).pop(_resultOf(min, max));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final focused = _minFocus.hasFocus
        ? _Bound.min
        : _maxFocus.hasFocus
        ? _Bound.max
        : null;
    final keypadOpen = _entry.usesKeypad && focused != null;
    // In large text the fields are taller than the sheet: Done stays under
    // them instead of ending the scroll out of view, and what deletes the
    // set ends the scroll.
    final pinned = isTightOf(context);
    final delete = widget.sets.length > 1
        ? DestructiveButton.quiet(
            icon: FLucideIcons.trash2,
            label: 'Delete set',
            onPress: () =>
                Navigator.of(context).pop(const SetTargetResult.delete()),
          )
        : null;
    final actions = SlideUpRoom(
      onDismiss: () => FocusScope.of(context).unfocus(),
      panel: !keypadOpen
          ? null
          : NumberKeypad(
              semanticsLabel: focused == _Bound.min
                  ? (widget.timed
                        ? (_range ? 'Shortest hold' : 'Time')
                        : (_range ? 'Min reps' : 'Reps'))
                  : (widget.timed ? 'Longest hold' : 'Max reps'),
              allowSign: false,
              // A plan stores whole reps.
              allowDecimal: false,
              live: false,
              logLabel: 'Done',
              onLog: _done,
              onKey: (key, digit) => _onKey(focused, key, digit),
              steps: _keypadSteps(focused),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppButton(label: 'Done', onPress: _done),
          if (!pinned && delete != null) ...[const SizedBox(height: 6), delete],
        ],
      ),
    );
    final sheet = SheetSurface(
      scrollable: true,
      footer: pinned ? actions : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            widget.title,
            style: theme.typography.body.lg.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            widget.subtitle,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
            ),
          ),
          const SizedBox(height: 14),
          SegmentedControl<bool>(
            segments: widget.timed
                ? const [Segment(false, 'One time'), Segment(true, 'Range')]
                : const [
                    Segment(false, 'Fixed reps'),
                    Segment(true, 'Rep range'),
                  ],
            value: _range,
            onChange: _setRange,
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(child: _group(context, _Bound.min)),
              if (_range) ...[
                SizedBox(
                  width: isTightOf(context) ? 44 : 28,
                  child: Text(
                    'to',
                    textAlign: TextAlign.center,
                    style: theme.typography.body.xs.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ),
                Expanded(child: _group(context, _Bound.max)),
              ],
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: theme.typography.body.xs.copyWith(
                  color: theme.colors.error,
                ),
              ),
            ),
          if (widget.allowInstructions)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: FTextField(
                control: FTextFieldControl.managed(controller: _instructions),
                label: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AppIcon(FLucideIcons.clipboardList, size: 16),
                    SizedBox(width: 7),
                    Flexible(child: Text('Instructions (optional)')),
                  ],
                ),
                hint: 'Tempo, form, how hard to push',
                minLines: 1,
                maxLines: 4,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [TextLimitFormatter(maxInstructionsLength)],
              ),
            ),
          if (widget.allowWarmup)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FTappable(
                onPress: () => setState(() => _warmup = !_warmup),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Warm-up set',
                              style: theme.typography.body.sm,
                            ),
                            Text(
                              'Not counted with the working sets',
                              style: theme.typography.body.xs.copyWith(
                                color: theme.colors.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FSwitch(
                        value: _warmup,
                        onChange: (value) => setState(() => _warmup = value),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_sameType > 1)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: FTappable(
                onPress: () => setState(() => _applyToAll = !_applyToAll),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _applyToAllLabel,
                              style: theme.typography.body.sm,
                            ),
                            Text(
                              widget.timed
                                  ? 'Time and instructions'
                                  : 'Reps and instructions',
                              style: theme.typography.body.xs.copyWith(
                                color: theme.colors.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FSwitch(
                        value: _applyToAll,
                        onChange: (value) =>
                            setState(() => _applyToAll = value),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (pinned) ?delete else ...[const SizedBox(height: 12), actions],
        ],
      ),
    );
    // The values are Material text fields; the sheet paints its own surface.
    return Material(type: MaterialType.transparency, child: sheet);
  }

  Widget _group(BuildContext context, _Bound bound) {
    final theme = context.theme;
    final controller = _controllerOf(bound);
    final style = theme.typography.body.xl.copyWith(
      fontSize: 26,
      fontWeight: FontWeight.w700,
      height: 1.15,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final label = switch ((bound, timed: widget.timed)) {
      (_Bound.min, timed: true) => _range ? 'shortest' : 'time',
      (_Bound.max, timed: true) => 'longest',
      (_Bound.min, timed: false) => _range ? 'min' : 'reps',
      (_Bound.max, timed: false) => 'max',
    };
    final value = TextField(
      controller: controller,
      focusNode: _focusOf(bound),
      keyboardType: _entry.usesKeypad
          ? TextInputType.none
          : TextInputType.number,
      inputFormatters: [
        if (widget.timed)
          const DurationInputFormatter()
        else ...[
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter('$_most'.length),
        ],
      ],
      textAlign: TextAlign.center,
      style: style,
      cursorColor: theme.colors.foreground,
      showCursor: true,
      enableInteractiveSelection: false,
      onChanged: (_) => setState(() => _error = null),
      decoration: const InputDecoration.collapsed(hintText: ''),
    );
    // With the steppers in the keypad the box is the number alone.
    final bare = _entry.usesKeypad;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // As tall as the number at this text size, or it covers its label.
        SizedBox(
          height: math.max(
            34,
            MediaQuery.textScalerOf(context).scale(26) * 1.15 + 4,
          ),
          child: value,
        ),
        Text(
          label,
          style: theme.typography.body.xs3.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
      ],
    );
    final group = Container(
      padding: bare ? const EdgeInsets.all(3) : null,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _focusOf(bound).hasFocus
              ? theme.colors.foreground
              : theme.colors.border,
        ),
      ),
      child: bare
          ? content
          : StepRow(
              what: _repsNameOf(bound),
              onStep: (direction) => _pressStep(bound, direction),
              child: content,
            ),
    );
    if (!bare) return group;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _focusOf(bound).requestFocus(),
      child: group,
    );
  }
}
