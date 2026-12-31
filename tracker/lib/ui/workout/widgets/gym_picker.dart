import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/ui/core/themes/accents.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/destructive.dart';
import 'package:tracker/ui/core/ui/edit_sheet.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/try_write.dart';
import 'package:tracker/ui/workout/widgets/past_workouts_gym.dart';
import 'package:tracker/utils/form_validators.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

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
/// for a workout that is over.
Future<Object?> showGymPicker(
  BuildContext context,
  List<Gym> gyms, {
  String title = 'Training at',
  int? currentId,
  bool includeNoGym = false,
  String noGymLabel = 'No gym',
  bool oneWorkoutOnly = false,
  bool live = true,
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
                    prefix: AppIcon(
                      gym.isPrimary
                          ? FLucideIcons.house
                          : FLucideIcons.dumbbell,
                    ),
                    title: NameText(gym.name),
                    subtitle: gym.isPrimary ? const Text('Home gym') : null,
                    suffix: gym.id == currentId
                        ? AppIcon(
                            FLucideIcons.check,
                            color: live ? accents.live : null,
                          )
                        : null,
                    selected: gym.id == currentId,
                    onPress: () => closeOwnRoute(sheetContext, gym),
                  ),
                if (includeNoGym)
                  FItem(
                    prefix: const AppIcon(FLucideIcons.ban),
                    title: NameText(noGymLabel),
                    onPress: () => closeOwnRoute(sheetContext, const NoGym()),
                  ),
                FItem(
                  prefix: const AppIcon(FLucideIcons.plus),
                  title: const NameText('Add gym'),
                  onPress: () async {
                    final added = await promptAddGym(sheetContext, gyms);
                    if (added != null && sheetContext.mounted) {
                      closeOwnRoute(sheetContext, added);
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

/// Adds a gym from the gym sheet, asking for its name only: each machine's
/// factor is estimated when a workout there ends, and Settings edits the
/// rest.
Future<Gym?> promptAddGym(BuildContext context, List<Gym> gyms) async {
  final repo = RepositoryScope.maybeOf(context);
  var nextOrder = 0;
  if (gyms.isNotEmpty) {
    nextOrder = gyms.map((g) => g.order).reduce((a, b) => a > b ? a : b) + 1;
  }
  final edit = await editGymSheet(
    context,
    title: 'Add gym',
    initial: Gym(name: '', order: nextOrder, isPrimary: gyms.isEmpty),
    getExistingGyms: repo?.gyms.getAll,
    save: repo?.gyms.put,
    nameOnly: true,
  );
  final created = edit?.gym;
  if (created != null && context.mounted) {
    await askPastWorkoutsGym(context, created);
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
enum GymAction { makeHome, estimate, delete }

/// What the gym sheet hands back: the gym as edited and, when one of its
/// actions closed it, what to do next. The edits are saved with it, except
/// for [GymAction.delete].
class GymEdit {
  const GymEdit(this.gym, [this.action]);

  final Gym gym;
  final GymAction? action;
}

class EditGymSheet extends StatefulWidget {
  const EditGymSheet({
    super.key,
    required this.title,
    required this.initial,
    this.getExistingGyms,
    this.save,
    this.nameOnly = false,
    this.actions = const {},
    this.keepReason,
    this.missing = const [],
  });

  final String title;
  final Gym initial;
  final Future<List<Gym>> Function()? getExistingGyms;

  /// Writes the gym before the sheet closes: a failed write keeps it open.
  final Future<void> Function(Gym gym)? save;

  /// Asks for the name alone, leaving the description as [initial] has it.
  final bool nameOnly;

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

  /// The exercises put back, saved with the rest.
  final Set<int> _putBack = {};

  String? _nameError;

  /// Set while the gym is written: a second tap must not add it twice.
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial.name);
    _description = TextEditingController(
      text: widget.initial.description ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save([GymAction? action]) async {
    if (_saving) return;
    final nameText = _name.text.trim();
    final nameError = _gymNameError(nameText);
    if (nameError != null) {
      setState(() => _nameError = nameError);
      return;
    }
    final candidate = Gym(
      name: nameText,
      description: _description.text.trim(),
      isPrimary: widget.initial.isPrimary,
      order: widget.initial.order,
      // What this sheet does not edit stays as it was.
      perExerciseMultipliers: widget.initial.perExerciseMultipliers,
      machineSetups: widget.initial.machineSetups,
      unavailableExercises: [
        for (final id in widget.initial.unavailableExercises)
          if (!_putBack.contains(id)) id,
      ],
    )..id = widget.initial.id;

    _saving = true;
    var taken = false;
    final saved = await tryWrite(context, 'gym-save', () async {
      final existing = await widget.getExistingGyms?.call() ?? const <Gym>[];
      taken = existing.any(
        (gym) => gym.id != widget.initial.id && sameGymName(gym, candidate),
      );
      if (!taken) await widget.save?.call(candidate);
    });
    // Before the route check: a sheet only covered must not stay dead.
    _saving = false;
    // Swiped away during the write: a pop would close the page beneath.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (!saved) return;
    if (taken) {
      showFailureToast(
        context,
        'A gym with this name already exists',
        duration: const Duration(seconds: 5),
      );
      return;
    }
    Navigator.of(context).pop(GymEdit(candidate, action));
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
              // The caret moving is a change too.
              onChange: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            inputFormatters: [TextLimitFormatter(maxNameLength)],
            label: const Text('Gym name'),
            error: _nameError == null ? null : Text(_nameError!),
          ),
          if (!widget.nameOnly) ...[
            const SizedBox(height: 12),
            FTextField(
              control: FTextFieldControl.managed(controller: _description),
              inputFormatters: [TextLimitFormatter(maxDescriptionLength)],
              label: const Text('Description (optional)'),
              minLines: 1,
              maxLines: null,
              keyboardType: TextInputType.multiline,
            ),
            _missing(),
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
                          title: NameText(exercise.title),
                          suffix: AppButton.secondary(
                            small: true,
                            label: 'Put back',
                            onPress: () =>
                                setState(() => _putBack.add(exercise.id)),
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
    return ItemCard(
      children: <FItemMixin>[
        if (widget.actions.contains(GymAction.makeHome))
          FItem(
            prefix: const AppIcon(FLucideIcons.house),
            title: const NameText('Make home gym'),
            subtitle: wrappingText('Other gyms then compare to it'),
            onPress: () => _save(GymAction.makeHome),
          ),
        if (widget.actions.contains(GymAction.estimate))
          FItem(
            prefix: const AppIcon(FLucideIcons.wandSparkles),
            title: const NameText('Estimate from my workouts'),
            onPress: () => _save(GymAction.estimate),
          ),
        if (widget.actions.contains(GymAction.delete))
          DestructiveItem(
            title: 'Delete gym',
            subtitle: widget.keepReason,
            onPress: widget.keepReason != null
                ? null
                : () =>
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
  Future<void> Function(Gym gym)? save,
  bool nameOnly = false,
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
      save: save,
      nameOnly: nameOnly,
      actions: actions,
      keepReason: keepReason,
      missing: missing,
    ),
  );
}
