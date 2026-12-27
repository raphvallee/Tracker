import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/split_share.dart';

/// What an edit did, for offering to undo it: "Set removed" from
/// "Bench Press".
class SplitEditNote {
  const SplitEditNote(this.what, this.item, {this.day});

  final String what;
  final String item;

  /// Position of the day edited; null for an edit to the split itself (its
  /// name, a day added, moved or removed), which that day's page leaves to
  /// the Splits page.
  final int? day;

  String get label => item.isEmpty ? what : '$what, $item';
}

/// A split being edited: the saved version editing started from, and the
/// edited one.
class SplitDraftEntry {
  const SplitDraftEntry({required this.base, required this.draft, this.undo});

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

  /// The last edit and the draft from before it, while it can be undone.
  /// Not saved with the draft: an app restart keeps the edits only.
  final ({SplitEditNote note, SplitDraft before})? undo;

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

  /// Changes [saved]'s draft. An edit with a [note] can be undone until the
  /// next one; typing has none.
  void edit(
    WorkoutSplit saved,
    SplitDraft Function(SplitDraft draft) change, {
    SetTarget? fallback,
    SplitEditNote? note,
  }) {
    final entry = state.entries[saved.id];
    final base = entry?.base ?? _fromSplit(saved, fallback);
    final before = entry?.draft ?? base;
    final draft = change(before);
    final undo = draft == before
        ? entry?.undo
        : note == null
        ? null
        : (note: note, before: before);
    final entries = {...state.entries};
    if (draft == base) {
      entries.remove(saved.id);
    } else {
      entries[saved.id] = SplitDraftEntry(base: base, draft: draft, undo: undo);
    }
    emit(SplitDraftsState(entries));
  }

  /// Takes back the last edit of [splitId]'s draft, when it can be undone.
  void undo(int splitId) {
    final entry = state.entries[splitId];
    final before = entry?.undo?.before;
    if (entry == null || before == null) return;
    final entries = {...state.entries};
    if (before == entry.base) {
      entries.remove(splitId);
    } else {
      entries[splitId] = SplitDraftEntry(base: entry.base, draft: before);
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
      final undo = entry.undo;
      if (!uses(entry.base) &&
          !uses(entry.draft) &&
          !(undo != null && uses(undo.before))) {
        continue;
      }
      changed = true;
      final base = next(entry.base);
      final draft = next(entry.draft);
      if (draft == base) {
        entries.remove(key);
      } else {
        entries[key] = SplitDraftEntry(
          base: base,
          draft: draft,
          undo: undo == null
              ? null
              : (note: undo.note, before: next(undo.before)),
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

  /// Drops any undo that would bring back the deleted [exerciseId].
  void forgetExercise(int exerciseId) => emit(
    SplitDraftsState({
      for (final MapEntry(:key, :value) in state.entries.entries)
        key: switch (value.undo) {
          final undo? when _has(undo.before, exerciseId) => SplitDraftEntry(
            base: value.base,
            draft: value.draft,
          ),
          _ => value,
        },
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
