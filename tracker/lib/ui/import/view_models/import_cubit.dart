import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tracker/domain/models/id_mark.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/import_choices.dart';

/// What a page of the import is about.
enum ImportStepType {
  /// What to bring at all.
  what,

  /// Many questions of one kind, answered at once or one by one.
  group,

  /// One question.
  question,

  /// Everything as it stands, and the button that imports it.
  ready,
}

/// A page of the import. Named by what it is about and not by its number: an
/// answer can add questions after it and take some away.
typedef ImportStep = ({ImportStepType type, ImportKind? kind, int id});

const _what = (type: ImportStepType.what, kind: null, id: 0);
const _ready = (type: ImportStepType.ready, kind: null, id: 0);

/// Where the import stands: [merge] is what Import would write now.
class ImportState {
  ImportState({
    required this.incoming,
    required this.current,
    required this.merge,
    this.choices = const ImportChoices(),
    this.settings = false,
    this.oneByOne = const {},
    this.answeredWith = const {},
    this.at,
  });

  /// More questions of one kind than this are first offered as one.
  static const _many = 5;

  final Backup incoming;
  final Backup current;
  final BackupMerge merge;
  final ImportChoices choices;

  /// Whether the backup's settings replace the ones here.
  final bool settings;

  /// The kinds whose many questions are asked one by one after all.
  final Set<ImportKind> oneByOne;

  /// Questions that got the answer of another, so they have no page.
  final Set<ImportItem> answeredWith;

  /// The page shown; null for the first.
  final ImportStep? at;

  late final List<ImportStep> steps = [
    if (!incoming.shared) _what,
    for (final kind in ImportKind.values)
      if (questionsOf(kind).length > _many && !oneByOne.contains(kind))
        (type: ImportStepType.group, kind: kind, id: 0)
      else
        for (final question in questionsOf(kind))
          if (!answeredWith.contains(question.item))
            (type: ImportStepType.question, kind: kind, id: question.id),
    if (incoming.shared || merge.questions.isNotEmpty) _ready,
  ];

  /// The place of [at] among [steps]. A page whose question is gone gives way
  /// to the next one without an answer.
  late final int index = switch (at) {
    null => 0,
    final at => switch (steps.indexOf(at)) {
      -1 => math.max(0, steps.indexWhere((step) => _follows(step, at))),
      final index => index,
    },
  };

  bool _follows(ImportStep step, ImportStep gone) => switch (step) {
    (type: ImportStepType.ready, kind: _, id: _) => true,
    (:final type, :final kind?, :final id) =>
      kind.index >= (gone.kind?.index ?? 0) &&
          (type == ImportStepType.group || !isAnswered((kind: kind, id: id))),
    _ => false,
  };

  ImportStep get step => steps[index];
  bool get isLast => index == steps.length - 1;

  bool isAnswered(ImportItem item) => choices.picks.containsKey(item);

  List<ImportQuestion> questionsOf(ImportKind kind) => [
    for (final question in merge.questions)
      if (question.kind == kind) question,
  ];

  /// The question about [item]; null once another answer took it away.
  ImportQuestion? questionOf(ImportItem item) =>
      merge.questions.where((q) => q.item == item).firstOrNull;

  /// What the page of [question] can answer along with it: the ones of its
  /// kind that have no answer yet.
  List<ImportItem> othersLike(ImportQuestion question) => [
    // Two splits are never merged the same way.
    if (question.kind != ImportKind.split)
      for (final other in questionsOf(question.kind))
        if (other.id != question.id && !isAnswered(other.item)) other.item,
  ];

  /// What nothing here looks like.
  List<ImportItem> freshOf(ImportKind kind) => [
    for (final item in merge.fresh)
      if (item.kind == kind) item,
  ];

  /// What looks like something here, so that it is asked about.
  List<ImportItem> alikeOf(ImportKind kind) => [
    for (final item in merge.alike)
      if (item.kind == kind) item,
  ];

  late final Map<int, WorkoutSession> _workouts = {
    for (final session in incoming.sessions) session.id: session,
  };
  late final Map<ImportItem, String> _titles = {
    for (final gym in incoming.gyms)
      (kind: ImportKind.gym, id: gym.id): gym.name,
    for (final e in incoming.exercises)
      (kind: ImportKind.exercise, id: e.id): e.title,
    for (final split in incoming.splits)
      (kind: ImportKind.split, id: split.id): split.title,
    for (final session in incoming.sessions)
      (kind: ImportKind.workout, id: session.id): session.title,
  };

  WorkoutSession workoutOf(ImportItem item) => _workouts[item.id]!;
  String titleOf(ImportItem item) => _titles[item]!;
  int daysOf(ImportItem split) =>
      incoming.splits.firstWhere((s) => s.id == split.id).splitDays.length;

  /// Whether [item] comes along, chosen or needed by something that is.
  bool comes(ImportItem item) =>
      !choices.leftOut.contains(item) || merge.needed.contains(item);

  bool get hasSomething => !merge.isEmpty || settings;

  /// Whether nothing was done here yet.
  bool get isNew => current.sessions.isEmpty && current.splits.isEmpty;
}

/// The answers given on the import's pages, and what they lead to. Nothing is
/// written here.
class ImportCubit extends Cubit<ImportState> {
  ImportCubit({required Backup incoming, required Backup current})
    : super(
        ImportState(
          incoming: incoming,
          current: current,
          merge: _plan(incoming, current, const ImportChoices()),
          // A phone with nothing on it takes the backup whole.
          settings:
              incoming.settings != null &&
              current.sessions.isEmpty &&
              current.splits.isEmpty,
        ),
      );

  static BackupMerge _plan(
    Backup incoming,
    Backup current,
    ImportChoices choices,
  ) => planBackupMerge(
    incoming,
    current,
    free: _freeIds(current),
    choices: choices,
  );

  /// Only to tell the records apart until they are written: the import takes
  /// its ids from the database.
  static FreeIds _freeIds(Backup current) {
    int past(Iterable<int> ids) => ids.fold(0, math.max) + 1;
    return (
      exercise: past([
        for (final e in current.exercises) e.id,
        for (final s in current.sessions)
          for (final set in s.sets) set.exerciseId,
      ]),
      gym: past(current.gyms.map((g) => g.id)),
      split: past(current.splits.map((s) => s.id)),
    );
  }

  void _emit({
    Backup? current,
    ImportChoices? choices,
    bool? settings,
    Set<ImportKind>? oneByOne,
    Set<ImportItem>? answeredWith,
    ImportStep? at,
  }) {
    final here = current ?? state.current;
    final chosen = choices ?? state.choices;
    emit(
      ImportState(
        incoming: state.incoming,
        current: here,
        merge: current == null && choices == null
            ? state.merge
            : _plan(state.incoming, here, chosen),
        choices: chosen,
        settings: settings ?? state.settings,
        oneByOne: oneByOne ?? state.oneByOne,
        answeredWith: answeredWith ?? state.answeredWith,
        at: at ?? state.at ?? state.step,
      ),
    );
  }

  /// The data here changed: the answers stay, what they mean is worked out
  /// again. One about a record that is gone from its question is taken back:
  /// it was not given for the one that is asked about instead.
  void refresh(Backup current) {
    final before = {for (final q in state.merge.questions) q.item: q.mineId};
    _emit(current: current);
    for (final q in state.merge.questions) {
      if (before[q.item] == q.mineId) before.remove(q.item);
    }
    final gone = before.keys.where(state.choices.picks.containsKey).toList();
    if (gone.isEmpty) return;
    _emit(
      choices: gone.fold<ImportChoices>(
        state.choices,
        (all, item) => all.withoutPick(item),
      ),
      answeredWith: state.answeredWith.difference(gone.toSet()),
    );
  }

  void answer(Iterable<ImportItem> items, ImportPick pick) =>
      _emit(choices: state.choices.withPick(items, pick));

  /// Answers [question] and, with it, [others], which then need no page.
  void answerWith(
    ImportQuestion question,
    ImportPick pick,
    List<ImportItem> others,
  ) => _emit(
    choices: state.choices.withPick([question.item, ...others], pick),
    answeredWith: {...state.answeredWith, ...others},
  );

  void takeLine(ImportQuestion question, Object line, {required bool theirs}) =>
      _emit(
        choices: state.choices.withSide(
          question.item,
          line,
          // What was answered, not what the lines add up to: the other lines
          // go by it.
          pick: state.choices.picks[question.item] ?? question.pick,
          theirs: theirs,
        ),
      );

  /// Back to how it was before it was answered.
  void unanswer(ImportItem item) =>
      _emit(choices: state.choices.withoutPick(item));

  /// Back to [choices], as they were when a sheet opened.
  void restore(ImportChoices choices) {
    if (!identical(choices, state.choices)) _emit(choices: choices);
  }

  /// A name is for the answer it was typed under, so it gives that one too.
  void name(ImportQuestion question, String name) => _emit(
    choices: state.choices
        .withPick([question.item], question.pick)
        .withName(question.item, name),
  );

  void bring(Iterable<ImportItem> items, {required bool bring}) =>
      _emit(choices: state.choices.withLeftOut(items, leftOut: !bring));

  /// Of [items], only [kept].
  void bringOnly(List<ImportItem> items, Set<ImportItem> kept) => _emit(
    choices: state.choices
        .withLeftOut(items, leftOut: true)
        .withLeftOut(kept, leftOut: false),
  );

  void bringSettings(bool bring) => _emit(settings: bring);

  /// Goes to the first of them, answered together before or not.
  void askOneByOne(ImportKind kind) => _emit(
    oneByOne: {...state.oneByOne, kind},
    at: (
      type: ImportStepType.question,
      kind: kind,
      id: state.questionsOf(kind).first.id,
    ),
  );

  void next() => _go(state.index + 1);
  void back() => _go(state.index - 1);
  void skipToEnd() => _go(state.steps.length - 1);

  void _go(int index) =>
      _emit(at: state.steps[index.clamp(0, state.steps.length - 1)]);
}
