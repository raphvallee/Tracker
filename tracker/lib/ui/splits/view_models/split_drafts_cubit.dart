import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/split_share.dart';

/// What an edit did, for offering to undo it: "Set removed" from
/// "Bench Press".
class SplitEditNote {
  const SplitEditNote(this.what, this.item, {this.day, this.typed = false});

  final String what;
  final String item;

  /// Position of the day edited; null for an edit to the split itself (its
  /// name, a day added, moved or removed), which that day's page leaves to
  /// the Splits page.
  final int? day;

  /// Typed in a field, a letter at a time: undone as one with the typing
  /// right before it in the same field.
  final bool typed;

  bool _continues(SplitEditNote last) =>
      typed && last.typed && what == last.what && day == last.day;

  String get label => item.isEmpty ? what : '$what, $item';
}

/// An edit that can be undone, and the draft from before it.
typedef SplitUndoStep = ({SplitEditNote note, SplitDraft before});

/// A split being edited: the saved version editing started from, and the
/// edited one.
class SplitDraftEntry {
  const SplitDraftEntry({
    required this.base,
    required this.draft,
    this.undos = const [],
  });

  static SplitDraftEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final base = json['base'];
    final draft = json['draft'];
    if (base is! Map || draft is! Map) return null;
    return SplitDraftEntry(
      base: SplitDraft.fromJson(Map<String, dynamic>.from(base)),
      draft: SplitDraft.fromJson(Map<String, dynamic>.from(draft)),
    );
  }

  final SplitDraft base;
  final SplitDraft draft;

  /// Every edit since [base], the last one at the end. Not saved with the
  /// draft: an app restart keeps the edits only.
  final List<SplitUndoStep> undos;

  /// What undoing the last edit takes back.
  SplitEditNote? get lastEdit => undos.lastOrNull?.note;

  /// What undoing the last edit of the day at [day] takes back.
  SplitEditNote? lastEditOf(int day) {
    final places = _placesSinceEditOf(day);
    return places == null ? null : undos[undos.length - places.length].note;
  }

  /// This entry without its last edit.
  SplitDraftEntry _undone() => SplitDraftEntry(
    base: base,
    draft: undos.last.before,
    undos: undos.sublist(0, undos.length - 1),
  );

  /// This entry without the last edit of the day at [day]. Edits made to the
  /// rest of the split since then stay, and can still be undone.
  SplitDraftEntry _undoneOf(int day) {
    final places = _placesSinceEditOf(day);
    if (places == null) return this;
    final step = undos.length - places.length;
    final restored = undos[step].before.days[places.first];
    // A day dragged since then stays marked as dragged.
    SplitDraft put(SplitDraft draft, int at) => draft.updateDay(
      at,
      (now) => restored.copyWith(reordered: now.reordered),
    );
    return SplitDraftEntry(
      base: base,
      draft: put(draft, day),
      undos: [
        ...undos.take(step),
        for (final (i, at) in places.indexed.skip(1))
          (note: undos[step + i].note, before: put(undos[step + i].before, at)),
      ],
    );
  }

  /// Where the day now at [day] was before each edit, from its own last edit
  /// on: days are added, moved and removed in between. Null when none of its
  /// edits can be undone.
  List<int>? _placesSinceEditOf(int day) {
    if (day < 0 || day >= draft.days.length) return null;
    final places = <int>[];
    var at = day;
    var after = draft;
    for (final (:note, :before) in undos.reversed) {
      if (note.day == null) {
        final same = after.days[at];
        if (before.days.elementAtOrNull(at) != same) {
          at = before.days.indexOf(same);
          // It was added or restored here.
          if (at < 0) return null;
        }
      }
      places.add(at);
      if (note.day == at) return places.reversed.toList();
      after = before;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'base': base.toJson(),
    'draft': draft.toJson(),
  };
}

class SplitDraftsState {
  SplitDraftsState([Map<int, SplitDraftEntry> entries = const {}])
    : entries = Map.unmodifiable(entries);

  factory SplitDraftsState.fromJson(Map<String, dynamic> json) {
    // Hydrated-state schema versioning, as WorkoutState/SettingsState: unknown
    // versions fall back to no drafts instead of crashing.
    switch (json['v'] as int? ?? 1) {
      case 1:
        final raw = json['entries'];
        return SplitDraftsState({
          if (raw is List)
            for (final entry in raw.map(SplitDraftEntry.fromJson).nonNulls)
              entry.draft.splitId: entry,
        });
      default:
        return SplitDraftsState();
    }
  }

  /// By split id. A split only has an entry while its draft differs from
  /// the saved version.
  final Map<int, SplitDraftEntry> entries;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'entries': [for (final entry in entries.values) entry.toJson()],
  };
}

/// Unsaved split edits. Every edit lands in a draft that is kept across app
/// restarts; [save] writes a draft to the database, [discard] drops it.
class SplitDraftsCubit extends HydratedCubit<SplitDraftsState> {
  SplitDraftsCubit({this.repository}) : super(SplitDraftsState());

  final TrackerRepository? repository;

  /// [saved]'s draft, or [saved] itself when it has none. [fallback] seeds
  /// exercises saved before planned sets existed.
  SplitDraft draftOf(WorkoutSplit saved, {SetTarget? fallback}) =>
      state.entries[saved.id]?.draft ?? _fromSplit(saved, fallback);

  /// The saved version [saved]'s draft is compared with.
  SplitDraft baseOf(WorkoutSplit saved, {SetTarget? fallback}) =>
      state.entries[saved.id]?.base ?? _fromSplit(saved, fallback);

  /// Changes [saved]'s draft. [note] says what the edit did, for undoing it.
  void edit(
    WorkoutSplit saved,
    SplitDraft Function(SplitDraft draft) change, {
    required SplitEditNote note,
    SetTarget? fallback,
  }) {
    final entry = state.entries[saved.id];
    final base = entry?.base ?? _fromSplit(saved, fallback);
    final before = entry?.draft ?? base;
    final draft = change(before);
    var undos = entry?.undos ?? const <SplitUndoStep>[];
    final last = undos.lastOrNull;
    if (last != null && note._continues(last.note)) {
      // Typed back to what it was: nothing is left to undo.
      if (draft == last.before) undos = undos.sublist(0, undos.length - 1);
    } else if (draft != before) {
      undos = [...undos, (note: note, before: before)];
    }
    _put(saved.id, SplitDraftEntry(base: base, draft: draft, undos: undos));
  }

  /// Takes back the last edit of [splitId]'s draft, when there is one.
  void undo(int splitId) {
    final entry = state.entries[splitId];
    if (entry == null || entry.undos.isEmpty) return;
    _put(splitId, entry._undone());
  }

  /// Takes back the last edit of the day at [day] of [splitId]'s draft, and
  /// no edit of another day.
  void undoDay(int splitId, int day) {
    final entry = state.entries[splitId];
    if (entry == null || entry.lastEditOf(day) == null) return;
    _put(splitId, entry._undoneOf(day));
  }

  /// An entry with nothing left to save goes.
  void _put(int splitId, SplitDraftEntry entry) {
    final entries = {...state.entries};
    if (entry.draft == entry.base) {
      entries.remove(splitId);
    } else {
      entries[splitId] = entry;
    }
    emit(SplitDraftsState(entries));
  }

  /// Gives [exerciseId]'s planned sets [target] in every draft, as the saved
  /// splits just got: its targets changed between reps and seconds. A draft
  /// without it is left as it is.
  void retarget(int exerciseId, SetTarget target) {
    bool uses(SplitDraft draft) => draft.days.any(
      (day) => day.exercises.any((row) => row.exerciseId == exerciseId),
    );
    SplitDraft next(SplitDraft draft) => draft.retargeted(exerciseId, target);
    final entries = {...state.entries};
    var changed = false;
    for (final MapEntry(:key, value: entry) in state.entries.entries) {
      if (!uses(entry.base) &&
          !uses(entry.draft) &&
          !entry.undos.any((step) => uses(step.before))) {
        continue;
      }
      changed = true;
      final base = next(entry.base);
      final draft = next(entry.draft);
      if (draft == base) {
        entries.remove(key);
      } else {
        // An edit to targets that are gone has nothing left to undo.
        final undos = <SplitUndoStep>[];
        var after = draft;
        for (final step in entry.undos.reversed) {
          final before = next(step.before);
          if (before == after) continue;
          undos.add((note: step.note, before: before));
          after = before;
        }
        entries[key] = SplitDraftEntry(
          base: base,
          draft: draft,
          undos: undos.reversed.toList(),
        );
      }
    }
    if (changed) emit(SplitDraftsState(entries));
  }

  /// Writes [splitId]'s draft to the database and drops it. A failed write
  /// throws and keeps the draft. [onWritten] gets the split as written just
  /// before the draft goes, so a page showing the draft never falls back to
  /// the split it read earlier.
  Future<void> save(
    int splitId, {
    void Function(WorkoutSplit saved)? onWritten,
  }) async {
    final entry = state.entries[splitId];
    if (entry == null) return;
    final repo = repository;
    if (repo != null) {
      final saved = await repo.splits.getById(splitId);
      if (saved != null) {
        entry.draft.writeTo(saved);
        // Another split may have taken the new name since it was typed.
        if (entry.draft.title != entry.base.title) {
          saved.title = freeName(saved.title, {
            for (final other in await repo.splits.getAll())
              if (other.id != splitId) normalizedName(other.title),
          });
        }
        await repo.splits.put(saved);
        onWritten?.call(saved);
      }
    }
    discard(splitId);
  }

  void discard(int splitId) {
    if (!state.entries.containsKey(splitId)) return;
    emit(SplitDraftsState({...state.entries}..remove(splitId)));
  }

  /// Whether an unsaved edit has the exercise [exerciseId]; with
  /// [beyondSaved], only in a split whose saved version does not.
  bool uses(int exerciseId, {bool beyondSaved = false}) =>
      state.entries.values.any(
        (entry) =>
            _has(entry.draft, exerciseId) &&
            !(beyondSaved && _has(entry.base, exerciseId)),
      );

  /// Drops every undo that would bring back the deleted [exerciseId], with
  /// the ones before it.
  void forgetExercise(int exerciseId) => emit(
    SplitDraftsState({
      for (final MapEntry(:key, :value) in state.entries.entries)
        key: SplitDraftEntry(
          base: value.base,
          draft: value.draft,
          undos: value.undos.sublist(
            value.undos.lastIndexWhere(
                  (step) => _has(step.before, exerciseId),
                ) +
                1,
          ),
        ),
    }),
  );

  static bool _has(SplitDraft draft, int exerciseId) => draft.days.any(
    (day) => day.exercises.any((item) => item.exerciseId == exerciseId),
  );

  /// Drops every draft: the splits they edit are gone (a restore that
  /// replaced everything).
  void discardAll() {
    if (state.entries.isEmpty) return;
    emit(SplitDraftsState(const {}));
  }

  static SplitDraft _fromSplit(WorkoutSplit saved, SetTarget? fallback) =>
      fallback == null
      ? SplitDraft.fromSplit(saved)
      : SplitDraft.fromSplit(saved, fallback: fallback);

  @override
  SplitDraftsState? fromJson(Map<String, dynamic> json) =>
      SplitDraftsState.fromJson(json);

  @override
  Map<String, dynamic>? toJson(SplitDraftsState state) => state.toJson();
}
