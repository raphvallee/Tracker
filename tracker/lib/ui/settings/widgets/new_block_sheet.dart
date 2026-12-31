import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/services/training_blocks.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/day_sheet.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// Opens the sheet that starts a new training block (start date, name,
/// starting weights) and, on Save, calls
/// `SettingsCubit.startTrainingBlock`. Refused with a message while a
/// workout runs. Returns whether a block was started; swiping the sheet
/// away cancels and returns false.
Future<bool> showNewBlockSheet(BuildContext context) async {
  WorkoutCubit? workout;
  try {
    workout = context.read<WorkoutCubit>();
  } on ProviderNotFoundException {
    workout = null;
  }
  if (workout?.state.isInProgress ?? false) {
    showFailureToast(
      context,
      'A workout is running',
      description: 'Finish or discard it first, then start a new block.',
    );
    return false;
  }
  final hasAssisted =
      RepositoryScope.maybeOf(context)?.sessions.hasAssistedSync() ?? false;
  final started = await showEditSheet<bool>(
    context,
    builder: (_) => _NewBlockSheet(
      settings: SettingsCubit.maybeOf(context),
      hasAssisted: hasAssisted,
    ),
  );
  return started ?? false;
}

enum _StartingWeights { fresh, p60, p70, p80, custom }

class _NewBlockSheet extends StatefulWidget {
  const _NewBlockSheet({required this.settings, required this.hasAssisted});

  final SettingsCubit? settings;

  /// Whether any set was ever done with help, which is not scaled.
  final bool hasAssisted;

  @override
  State<_NewBlockSheet> createState() => _NewBlockSheetState();
}

class _NewBlockSheetState extends State<_NewBlockSheet> {
  late final DateTime _now = DateTime.now();
  late DateTime _start = _now;
  _StartingWeights _startingWeights = _StartingWeights.fresh;
  final _name = TextEditingController();
  final _percentage = TextEditingController(text: '75');
  bool _percentageError = false;

  /// The custom percentage, when typed and between 10 and 100 inclusive.
  int? get _customPercent {
    final percent = int.tryParse(_percentage.text.trim());
    return percent != null &&
            percent >= TrainingBlock.minCarryOverPercent &&
            percent <= TrainingBlock.maxCarryOverPercent
        ? percent
        : null;
  }

  /// What the block carries over, as saved: null starts fresh.
  int? get _carryOverPercent => switch (_startingWeights) {
    _StartingWeights.fresh => null,
    _StartingWeights.p60 => 60,
    _StartingWeights.p70 => 70,
    _StartingWeights.p80 => 80,
    _StartingWeights.custom => _customPercent,
  };

  String get _startingWeightsDescription {
    if (_startingWeights == _StartingWeights.fresh) {
      return 'No suggested weights. Work back up from your first set.';
    }
    final percent = _carryOverPercent;
    if (percent == null) return 'Choose a percentage between 10 and 100.';
    return 'Suggested weights are $percent% of what you last lifted before '
        'this block.'
        '${widget.hasAssisted ? ' Assisted weights stay the same.' : ''}';
  }

  /// The earliest a new block may start: the current block's start, or null
  /// when there is no current block.
  DateTime? get _earliest => widget.settings == null
      ? null
      : earliestBlockStart(widget.settings!.state.trainingBlocks, now: _now);

  @override
  void dispose() {
    _name.dispose();
    _percentage.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final earliest = _earliest;
    // A generous bound when no block is running yet: backdating further
    // than ten years back would only hide workouts nobody remembers.
    final firstDate = earliest == null
        ? DateTime(_now.year - 10, 1, 1)
        : DateTime(earliest.year, earliest.month, earliest.day);
    final picked = await showDaySheet(
      context,
      title: 'Starts',
      initial: _start,
      first: firstDate,
      today: DateTime(_now.year, _now.month, _now.day),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final sameDay =
          picked.year == _now.year &&
          picked.month == _now.month &&
          picked.day == _now.day;
      // Today starts now; an earlier day starts at midnight, never before
      // the current block.
      _start = sameDay
          ? _now
          : (earliest != null && picked.isBefore(earliest) ? earliest : picked);
    });
  }

  void _save() {
    if (_startingWeights == _StartingWeights.custom && _customPercent == null) {
      setState(() => _percentageError = true);
      return;
    }
    final settings = widget.settings;
    if (settings == null) {
      Navigator.of(context).pop(false);
      return;
    }
    // Untouched today, or today picked: the block starts at the moment of
    // saving, not when the sheet opened.
    final saveNow = DateTime.now();
    final start =
        _start.year == saveNow.year &&
            _start.month == saveNow.month &&
            _start.day == saveNow.day
        ? saveNow
        : _start;
    settings.startTrainingBlock(
      start: start,
      name: _name.text,
      carryOverPercent: _carryOverPercent,
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return EditSheet(
      title: 'Start new block',
      description:
          'Graphs, PRs and suggested weights start over. '
          'Nothing is deleted.',
      actionLabel: 'Start new block',
      onAction: _save,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ItemCard(
            children: <FItemMixin>[
              FItem(
                title: const NameText('Starts'),
                details: Text(
                  shortDateLabel(_start, dateFormatOf(context), now: _now),
                ),
                suffix: const AppIcon(FLucideIcons.chevronRight),
                onPress: _pickDate,
              ),
            ],
          ),
          const SizedBox(height: 12),
          FTextField(
            control: FTextFieldControl.managed(controller: _name),
            inputFormatters: [TextLimitFormatter(maxNameLength)],
            label: const Text('Name (optional)'),
            textCapitalization: TextCapitalization.sentences,
            onSubmit: (_) => _save(),
          ),
          const SizedBox(height: 16),
          FSelect<_StartingWeights>(
            label: const Text('Starting weights'),
            description: Text(_startingWeightsDescription),
            items: const {
              'Start fresh': _StartingWeights.fresh,
              '60%': _StartingWeights.p60,
              '70%': _StartingWeights.p70,
              '80%': _StartingWeights.p80,
              'Custom percentage': _StartingWeights.custom,
            },
            control: FSelectControl<_StartingWeights>.lifted(
              value: _startingWeights,
              onChange: (v) => setState(() {
                if (v != null) {
                  _startingWeights = v;
                  _percentageError = false;
                }
              }),
            ),
          ),
          AnimatedReveal(
            child: _startingWeights == _StartingWeights.custom
                ? Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FTextField(
                      control: FTextFieldControl.managed(
                        controller: _percentage,
                        onChange: (_) =>
                            setState(() => _percentageError = false),
                      ),
                      label: const Text('Percentage'),
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      suffixBuilder: (context, style, variants) => Padding(
                        padding: const EdgeInsetsDirectional.only(end: 12),
                        child: Text(
                          '%',
                          style: context.theme.typography.body.xs.copyWith(
                            color: context.theme.colors.mutedForeground,
                          ),
                        ),
                      ),
                      error: _percentageError
                          ? const Text(
                              'Choose a percentage between 10 and 100.',
                            )
                          : null,
                      onSubmit: (_) => _save(),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}
