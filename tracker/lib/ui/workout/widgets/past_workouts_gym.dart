import 'dart:async';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/models/gym.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';

/// The toast offering Undo, while it can still be up.
FToasterEntry? _offer;

/// Ends that offer: called once a workout is saved from Edit workout.
void endFirstGymUndo() {
  if (_offer case final offer? when offer.showing) offer.dismiss();
  _offer = null;
}

/// Call once [gym] is stored as a new one. If it is the only gym, asks
/// whether the workouts without a gym were done there.
Future<void> askPastWorkoutsGym(BuildContext context, Gym gym) async {
  final repo = RepositoryScope.maybeOf(context);
  if (repo == null) return;
  // The gym sheet closes after the question; the toasts outlive it.
  final root = Navigator.of(context, rootNavigator: true).context;
  try {
    final gyms = await repo.gyms.getAll();
    if (gyms.length != 1 || gyms.single.id != gym.id) return;
    final count = await repo.sessions.countWithoutGym();
    if (count == 0 || !context.mounted) return;
    final yes = await showConfirmSheet(
      context,
      title: 'Were your past workouts at this gym?',
      message:
          '${plural('past workout', count)} ${count == 1 ? 'has' : 'have'} no '
          'gym. Without one, machine and cable sets stay out of graphs and '
          'suggested weights.',
      confirmLabel: 'Yes',
      cancelLabel: 'No',
    );
    if (!yes) return;
    final changed = await repo.sessions.addGymWhereNone(gym.id);
    // What stood for a variant without a gym stands there too.
    final placed = await repo.exercises.placeVariantsAt(gym.id);
    unawaited(_refreshFactors(repo));
    if (!root.mounted) return;
    _offer = showToast(
      root,
      'Gym added',
      duration: const Duration(seconds: 5),
      suffixBuilder: (_, entry) => AppButton.secondary(
        small: true,
        label: 'Undo',
        onPress: () async {
          entry.dismiss();
          try {
            await repo.sessions.removeGym(gym.id, changed);
            await repo.exercises.placeVariantsAt(gym.id, undo: placed);
          } catch (error, stackTrace) {
            AppLog.error('first-gym-undo', error, stackTrace);
            if (root.mounted) _say(root, 'Could not undo.');
            return;
          }
          await _refreshFactors(repo);
        },
      ),
    );
  } catch (error, stackTrace) {
    AppLog.error('first-gym-workouts', error, stackTrace);
    if (root.mounted) {
      _say(root, 'Could not add the gym to your past workouts.');
    }
  }
}

void _say(BuildContext context, String message) =>
    showFailureToast(context, message, duration: const Duration(seconds: 5));

Future<void> _refreshFactors(TrackerRepository repo) async {
  try {
    await refreshGymFactors(repo);
  } catch (error, stackTrace) {
    AppLog.error('first-gym-factors', error, stackTrace);
  }
}
