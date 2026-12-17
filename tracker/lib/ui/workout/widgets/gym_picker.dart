import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/domain/services/gym_equivalence.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/utils/form_validators.dart';
import 'package:tracker/utils/decimal_input.dart';

class NoGym {
  const NoGym();
}

/// The gym sheet: every gym, a check on the one in use ([currentId]) and a
/// row to add one. Resolves to the [Gym] picked, a [NoGym] for the
/// [includeNoGym] row, or null when it closes without a choice.
///
/// [oneWorkoutOnly] adds the note that another gym counts for one workout
/// and the next starts at home again: true where a workout's gym is picked.
/// [live] checks the gym in use in the live accent; false checks it in ink,
/// for a workout that is over. [noteOf] adds a line to a gym, such as what
/// it lacks for the workout ([gymLacks]).
Future<Object?> showGymPicker(
  BuildContext context,
  List<Gym> gyms, {
  String title = 'Training at',
  int? currentId,
  bool includeNoGym = false,
  String noGymLabel = 'No gym',
  bool oneWorkoutOnly = false,
  bool live = true,
  String? Function(Gym gym)? noteOf,
}) {
  return showFSheet<Object>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.85,
    builder: (sheetContext) {
      final theme = sheetContext.theme;
      final accents = TrackerAccents.of(sheetContext);
      Gym? home;
      for (final gym in gyms) {
        if (gym.isPrimary) home = gym;
      }
      return SheetSurface(
        scrollable: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            ItemCard(
              divider: .full,
              children: <FItem>[
                for (final gym in gyms)
                  FItem(
                    prefix: Icon(
                      gym.isPrimary
                          ? FLucideIcons.house
                          : FLucideIcons.dumbbell,
                    ),
                    title: Text(gym.name, overflow: TextOverflow.ellipsis),
                    subtitle: switch ((gym.isPrimary, noteOf?.call(gym))) {
                      (true, final note?) => wrappingText('Home gym. $note'),
                      (false, final note?) => wrappingText(note),
                      (true, null) => const Text('Home gym'),
                      (false, null) => null,
                    },
                    suffix: gym.id == currentId
                        ? Icon(
                            FLucideIcons.check,
                            color: live ? accents.live : null,
                          )
                        : null,
                    selected: gym.id == currentId,
                    onPress: () => Navigator.of(sheetContext).pop(gym),
                  ),
                if (includeNoGym)
                  FItem(
                    prefix: const Icon(FLucideIcons.ban),
                    title: Text(noGymLabel),
                    onPress: () =>
                        Navigator.of(sheetContext).pop(const NoGym()),
                  ),
                FItem(
                  prefix: const Icon(FLucideIcons.plus),
                  title: const Text('Add a gym'),
                  onPress: () async {
                    final added = await promptAddGym(sheetContext, gyms);
                    if (added != null && sheetContext.mounted) {
                      Navigator.of(sheetContext).pop(added);
                    }
                  },
                ),
              ],
            ),
            if (oneWorkoutOnly && home != null && gyms.length > 1) ...[
              const SizedBox(height: 12),
              Text(
                'Another gym counts for this workout only. The next one '
                'starts at ${home.name}.',
                style: theme.typography.body.xs.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// The exercises of [plan] that [gym] does not have, in words; null when
/// none is known to be missing.
String? gymLacks(Gym gym, List<PlanExercise> plan) {
  final missing = [
    for (final row in plan)
      if (gym.unavailableExercises.contains(row.exerciseId)) row.name,
  ];
  return switch (missing) {
    [] => null,
    [final name] => 'No $name',
    [final first, final second] => 'No $first or $second',
    _ => 'No ${missing.first} and ${missing.length - 1} more',
  };
}

/// Adds a gym from the gym sheet, asking for its name only: the weight
/// multiplier is estimated when a workout there ends, and Settings edits
/// the rest.
Future<Gym?> promptAddGym(BuildContext context, List<Gym> gyms) async {
  final repo = RepositoryScope.maybeOf(context);
  var nextOrder = 0;
  if (gyms.isNotEmpty) {
    nextOrder = gyms.map((g) => g.order).reduce((a, b) => a > b ? a : b) + 1;
  }
  final edit = await editGymSheet(
    context,
    title: 'New gym',
    initial: Gym(name: '', order: nextOrder, isPrimary: gyms.isEmpty),
    getExistingGyms: repo?.gyms.getAll,
    nameOnly: true,
  );
  final created = edit?.gym;
  if (created != null && repo != null) {
    await repo.gyms.put(created);
  }
  return created;
}

String? _gymNameError(String value) => requiredText(value);

String _normalizeGymField(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

bool sameGymName(Gym first, Gym second) =>
    _normalizeGymField(first.name) == _normalizeGymField(second.name) &&
    _normalizeGymField(first.description ?? '') ==
        _normalizeGymField(second.description ?? '');

String _fmtGym(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toStringAsFixed(2);

String fmtGym(double v) => _fmtGym(v);

/// What the gym sheet can do to a gym besides editing it.
enum GymAction { makeHome, estimate, equipment, delete }

/// What the gym sheet hands back: the gym as edited and, when one of its
/// actions closed it, what to do next. The edits are saved with it, except
/// for [GymAction.delete].
class GymEdit {
  const GymEdit(this.gym, [this.action]);

  final Gym gym;
  final GymAction? action;
}

/// The weight a gym's machines are compared with, in [unit].
double _comparedWeight(WeightUnit unit) =>
    unit == WeightUnit.kilograms ? 100 : 200;

/// What a weight on a machine at [gym] feels like at the home gym: the
/// round weight there and the weight here, in [unit] ("100 kg", "90 kg").
(String, String) gymFeelsLike(Gym gym, WeightUnit unit) {
  final there = _comparedWeight(unit);
  final home = (there * gym.multiplier * 10).round() / 10;
  return (
    '${formatDecimal(there)} ${unit.symbol}',
    '${formatDecimal(home)} ${unit.symbol}',
  );
}

class EditGymSheet extends StatefulWidget {
  const EditGymSheet({
    super.key,
    required this.title,
    required this.initial,
    this.getExistingGyms,
    this.nameOnly = false,
    this.homeName,
    this.actions = const {},
    this.keepReason,
    this.missing = const [],
  });

  final String title;
  final Gym initial;
  final Future<List<Gym>> Function()? getExistingGyms;

  /// Asks for the name alone, leaving the description and multiplier as
  /// [initial] has them.
  final bool nameOnly;

  /// The home gym's name, for what the comparison is against.
  final String? homeName;

  /// What else can be done to the gym from here.
  final Set<GymAction> actions;

  /// Why the gym cannot be deleted now; null when it can.
  final String? keepReason;

  /// The exercises the gym does not have, which can be put back here.
  final List<Exercise> missing;

  @override
  State<EditGymSheet> createState() => _EditGymSheetState();
}

class _EditGymSheetState extends State<EditGymSheet> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  final _feelsLike = TextEditingController();

  /// [_feelsLike] as the gym has it: left alone, its factor is kept exactly
  /// instead of being worked out again from a rounded weight.
  late String _feltLike;
  late WeightUnit _unit;
  bool _didInit = false;

  /// The exercises put back, saved with the rest.
  final Set<int> _putBack = {};

  String? _nameError;
  String? _feelsLikeError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial.name);
    _description = TextEditingController(
      text: widget.initial.description ?? '',
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInit) return;
    _didInit = true;
    _unit = weightUnitOf(context);
    _feltLike = formatDecimal(
      (_comparedWeight(_unit) * widget.initial.multiplier * 10).round() / 10,
    );
    _feelsLike.text = _feltLike;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _feelsLike.dispose();
    super.dispose();
  }

  bool get _asksFactor => !widget.nameOnly && !widget.initial.isPrimary;

  /// The factor the weight typed makes; null when it is not a likely one.
  double? get _factor {
    if (!_asksFactor || _feelsLike.text.trim() == _feltLike) {
      return widget.initial.multiplier;
    }
    final weight = parseDecimal(_feelsLike.text);
    if (weight == null) return null;
    final factor = weight / _comparedWeight(_unit);
    return factor < minGymFactor || factor > maxGymFactor ? null : factor;
  }

  Future<void> _save([GymAction? action]) async {
    final nameText = _name.text.trim();
    final nameError = _gymNameError(nameText);
    final factor = _factor;
    if (nameError != null || factor == null) {
      final there = _comparedWeight(_unit);
      setState(() {
        _nameError = nameError;
        _feelsLikeError = factor != null
            ? null
            : 'Enter a weight from ${formatDecimal(there * minGymFactor)} to '
                  '${formatDecimal(there * maxGymFactor)} ${_unit.symbol}.';
      });
      return;
    }
    final candidate = Gym(
      name: nameText,
      description: _description.text.trim(),
      isPrimary: widget.initial.isPrimary,
      order: widget.initial.order,
      multiplier: widget.initial.isPrimary ? 1.0 : factor,
      // What this sheet does not edit stays as it was.
      perExerciseMultipliers: widget.initial.perExerciseMultipliers,
      machineSetups: widget.initial.machineSetups,
      unavailableExercises: [
        for (final id in widget.initial.unavailableExercises)
          if (!_putBack.contains(id)) id,
      ],
    )..id = widget.initial.id;

    final existing = await widget.getExistingGyms?.call() ?? const <Gym>[];
    if (existing.any(
      (gym) => gym.id != widget.initial.id && sameGymName(gym, candidate),
    )) {
      if (mounted) {
        showFToast(
          context: context,
          title: const Text('A gym with this name already exists'),
        );
      }
      return;
    }
    if (mounted) Navigator.of(context).pop(GymEdit(candidate, action));
  }

  @override
  Widget build(BuildContext context) {
    return EditSheet(
      title: widget.title,
      onAction: _save,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          FTextField(
            control: FTextFieldControl.managed(
              controller: _name,
              onChange: (_) => setState(() => _nameError = null),
            ),
            label: const Text('Gym name'),
            error: _nameError == null ? null : Text(_nameError!),
          ),
          if (!widget.nameOnly) ...[
            const SizedBox(height: 12),
            FTextField(
              control: FTextFieldControl.managed(controller: _description),
              label: const Text('Description (optional)'),
              minLines: 1,
              maxLines: null,
              keyboardType: TextInputType.multiline,
            ),
            if (_asksFactor) ...[
              const SizedBox(height: 12),
              FTextField(
                control: FTextFieldControl.managed(
                  controller: _feelsLike,
                  onChange: (_) => setState(() => _feelsLikeError = null),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                label: Text(
                  '${formatDecimal(_comparedWeight(_unit))} ${_unit.symbol} on '
                  'a machine here feels like',
                ),
                description: Text(
                  'At ${widget.homeName ?? 'your home gym'}, for machines not '
                  'measured here yet. Plates and dumbbells weigh the same '
                  'everywhere.',
                ),
                suffixBuilder: (context, style, variants) => Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Text(
                    _unit.symbol,
                    style: context.theme.typography.body.xs.copyWith(
                      color: context.theme.colors.mutedForeground,
                    ),
                  ),
                ),
                error: _feelsLikeError == null ? null : Text(_feelsLikeError!),
              ),
            ],
            if (!widget.actions.contains(GymAction.equipment)) _missing(),
            if (widget.actions.isNotEmpty) ...[
              const SizedBox(height: 16),
              _actions(context),
            ],
          ],
        ],
      ),
    );
  }

  /// What the gym does not have, each with a way to put it back.
  Widget _missing() {
    final missing = [
      for (final exercise in widget.missing)
        if (!_putBack.contains(exercise.id)) exercise,
    ];
    return AnimatedReveal(
      child: missing.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 16),
                FLabel(
                  layout: .vertical,
                  label: const Text('Not at this gym'),
                  child: ItemCard(
                    children: <FItem>[
                      for (final exercise in missing)
                        FItem(
                          title: Text(exercise.title),
                          suffix: FButton(
                            variant: .outline,
                            size: .sm,
                            mainAxisSize: .min,
                            onPress: () =>
                                setState(() => _putBack.add(exercise.id)),
                            child: const Text('Put back'),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _actions(BuildContext context) {
    final destructive = context.theme.colors.destructive;
    final keepReason = widget.keepReason;
    return ItemCard(
      children: <FItem>[
        if (widget.actions.contains(GymAction.equipment))
          FItem(
            prefix: const Icon(FLucideIcons.listChecks),
            title: const Text('What this gym has'),
            subtitle: wrappingText(
              widget.missing.isEmpty
                  ? 'Every exercise'
                  : '${plural('exercise', widget.missing.length)} missing',
            ),
            onPress: () => _save(GymAction.equipment),
          ),
        if (widget.actions.contains(GymAction.makeHome))
          FItem(
            prefix: const Icon(FLucideIcons.house),
            title: const Text('Make home gym'),
            subtitle: wrappingText('Other gyms then compare to it'),
            onPress: () => _save(GymAction.makeHome),
          ),
        if (widget.actions.contains(GymAction.estimate))
          FItem(
            prefix: const Icon(FLucideIcons.wandSparkles),
            title: const Text('Estimate from my workouts'),
            onPress: () => _save(GymAction.estimate),
          ),
        if (widget.actions.contains(GymAction.delete))
          FItem(
            prefix: Icon(
              FLucideIcons.trash2,
              color: keepReason == null ? destructive : null,
            ),
            title: Text(
              'Delete gym',
              style: keepReason == null ? TextStyle(color: destructive) : null,
            ),
            subtitle: keepReason == null ? null : wrappingText(keepReason),
            enabled: keepReason == null,
            onPress: () =>
                Navigator.of(context)
                    .pop(GymEdit(widget.initial, GymAction.delete)),
          ),
      ],
    );
  }
}

Future<GymEdit?> editGymSheet(
  BuildContext context, {
  required String title,
  required Gym initial,
  Future<List<Gym>> Function()? getExistingGyms,
  bool nameOnly = false,
  String? homeName,
  Set<GymAction> actions = const {},
  String? keepReason,
  List<Exercise> missing = const [],
}) {
  return showEditSheet<GymEdit>(
    context,
    builder: (_) => EditGymSheet(
      title: title,
      initial: initial,
      getExistingGyms: getExistingGyms,
      nameOnly: nameOnly,
      homeName: homeName,
      actions: actions,
      keepReason: keepReason,
      missing: missing,
    ),
  );
}
