import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/domain/services/session_merge.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/import/view_models/import_cubit.dart';

// What the import says. Everything it asks and does is worded here, so that a
// page, a sheet and a list say the same thing about the same choice.

String countOf(ImportKind kind, int n, [String about = '']) =>
    plural('$about${kind.name}', n);

IconData iconOf(ImportKind kind) => switch (kind) {
  ImportKind.gym => FLucideIcons.mapPin,
  ImportKind.exercise => FLucideIcons.dumbbell,
  ImportKind.split => FLucideIcons.clipboardList,
  ImportKind.workout => FLucideIcons.calendarDays,
};

/// "a", "a and b", "a, b and c".
String listed(List<String> items) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';

/// The file's side in a table's head.
String theirSide({required bool shared}) => shared ? 'Shared' : 'Backup';

String _theirs({required bool shared}) => shared ? 'shared' : "backup's";

String questionTitle(ImportQuestion question) => switch (question) {
  GymQuestion() => 'Is this the same gym?',
  ExerciseQuestion() => 'Is this the same exercise?',
  SplitQuestion() => 'You already have this split',
  WorkoutQuestion(:final lines) =>
    lines.every((line) => line.mine == null)
        ? 'The backup has more sets'
        : 'Which sets are right?',
};

/// What the question is about, as its row is called.
String questionName(BuildContext context, ImportQuestion question) =>
    switch (question) {
      GymQuestion(:final theirs) => theirs.name,
      ExerciseQuestion(:final theirs) => theirs.title,
      SplitQuestion(:final title) => title,
      WorkoutQuestion(:final mine) => dateTimeLabel(
        mine.startTime,
        dateFormatOf(context),
      ),
    };

/// Why it is asked, in one line without a full stop.
String questionReason(BuildContext context, ImportQuestion question) =>
    switch (question) {
      GymQuestion() => 'Same name as yours',
      ExerciseQuestion(:final mine) => 'Looks like your ${mine.title}',
      SplitQuestion(:final comparison, :final mine, :final title) =>
        comparison.isSame
            ? mine.title == title
                  ? 'The same plan'
                  : 'The same plan as your ${mine.title}'
            : comparison.lines.isEmpty
            ? 'Same name, in another order'
            : 'Same name, other plan',
      WorkoutQuestion(:final lines) =>
        lines.length == 1 && lines.single.mine != null
            ? '${lineLabel(lines.single)}: '
                  '${setText(context, lines.single, lines.single.mine!)} or '
                  '${setText(context, lines.single, lines.single.theirs)}'
            : lines.every((line) => line.mine == null)
            ? '${plural('set', lines.length)} only in the backup'
            : '${plural('set', lines.length)} not the same',
    };

/// The line under a question's title.
String questionSubtitle(BuildContext context, ImportQuestion question) =>
    switch (question) {
      ExerciseQuestion() => 'The names are close.',
      WorkoutQuestion(:final mine) =>
        '${questionName(context, question)}, ${mine.title}',
      _ =>
        '${questionName(context, question)}. '
            '${questionReason(context, question)}.',
    };

String pickLabel(ImportPick pick, {required bool shared}) => switch (pick) {
  ImportPick.merge => 'Merge',
  ImportPick.keepBoth => 'Keep both',
  ImportPick.mine => 'Keep mine',
  ImportPick.theirs => 'Use ${_theirs(shared: shared)}',
};

/// [pickLabel] as the answer to the question's title.
String answerLabel(
  ImportQuestion question,
  ImportPick pick, {
  required bool shared,
}) => switch ((question, pick)) {
  (GymQuestion() || ExerciseQuestion(), ImportPick.merge) => 'Yes, merge them',
  (GymQuestion() || ExerciseQuestion(), _) => 'No, keep both',
  _ => pickLabel(pick, shared: shared),
};

/// What was chosen, at the end of a question's row.
String chosenLabel(ImportQuestion question, {required bool shared}) =>
    question is WorkoutQuestion && question.mixed
    ? 'Some of each'
    : pickLabel(question.pick, shared: shared);

/// What comes of [pick].
String pickResult(
  ImportQuestion question,
  ImportPick pick, {
  required bool shared,
}) {
  final from = shared ? 'The shared one' : 'The one in the backup';
  // The name it has now, or the one it would get.
  final name = switch (question) {
    GymQuestion(:final name, :final mine) =>
      question.pick == pick ? name : mine.name,
    ExerciseQuestion(:final name, :final mine, :final theirs) =>
      question.pick == pick
          ? name
          : pick == ImportPick.merge
          ? mine.title
          : theirs.title,
    SplitQuestion(:final name) => name,
    WorkoutQuestion() => '',
  };
  final named = question.pick == pick;
  return switch (question) {
    GymQuestion(:final myUse, :final theirUse) =>
      pick == ImportPick.merge
          ? 'One gym with ${plural('workout', myUse.workouts + theirUse.workouts)}. '
                'They cannot be told apart again.'
          : named
          ? 'Two gyms. $from is added as $name.'
          : 'Two gyms, each with its own workouts.',
    ExerciseQuestion(:final myUse, :final theirUse) =>
      pick == ImportPick.merge
          ? shared
                ? 'The split uses your $name.'
                : 'One exercise with one history of '
                      '${plural('set', myUse.sets + theirUse.sets)}.'
          : 'Two exercises. $name is added next to yours.',
    SplitQuestion() => switch (pick) {
      ImportPick.merge => 'One split. You choose where they differ.',
      ImportPick.keepBoth =>
        named
            ? 'Two splits. $from is added as $name.'
            : 'Two splits, each with its own plan.',
      ImportPick.mine => 'Your split stays as it is.',
      ImportPick.theirs =>
        'Your plan is replaced by the ${shared ? 'shared one' : "backup's"}. '
            'Past workouts stay.',
    },
    WorkoutQuestion(:final lines) =>
      lines.every((line) => line.mine == null)
          ? pick == ImportPick.mine
                ? 'Your workout stays as it is.'
                : '${plural('set', lines.length)} added to your workout.'
          : pick == ImportPick.mine
          ? 'Your numbers stay as they are.'
          : "The backup's numbers replace yours.",
  };
}

/// "Barbell Row, set 2".
String lineLabel(SetLine line) => '${line.exercise}, ${line.setName}';

String setText(BuildContext context, SetLine line, WorkoutSet set) {
  final text = setLabel(context, set.weight, set.reps, timed: line.timed);
  // The line is named after the backup's set, which can be the other type.
  final others = line.mine != null && line.mine!.type != line.theirs.type;
  return others && set.isWarmup ? '$text warm-up' : text;
}

/// Why many of [kind] are asked about, without a full stop.
String groupReason(ImportKind kind, {bool one = false}) => switch (kind) {
  ImportKind.gym => 'Same name as yours',
  ImportKind.exercise => one ? 'Looks like yours' : 'Look like yours',
  ImportKind.split => 'Same name, other plan',
  ImportKind.workout => 'Some sets are not the same',
};

/// The title and the line under it when many of one kind are asked about as
/// one.
({String title, String about}) groupWords(ImportKind kind, int n) =>
    switch (kind) {
      ImportKind.workout => (
        title: '${plural('workout', n)} are not the same',
        about: 'They are on both sides, but some sets have other numbers.',
      ),
      ImportKind.exercise => (
        title: '${plural('exercise', n)} look like yours',
        about: 'Another name, maybe the same thing.',
      ),
      _ => (
        title: 'You have ${countOf(kind, n)} of the same name',
        about: 'Maybe the same, maybe not.',
      ),
    };

/// The picks that make sense for all questions of [kind] at once, and what
/// they do.
List<(ImportPick, String)> groupPicks(ImportKind kind) => switch (kind) {
  ImportKind.workout => const [
    (ImportPick.mine, 'Your numbers stay as they are.'),
    (ImportPick.theirs, "The backup's numbers replace yours."),
  ],
  ImportKind.split => const [
    (ImportPick.keepBoth, 'Each stays on its own.'),
    (ImportPick.mine, 'Your splits stay as they are.'),
    (
      ImportPick.merge,
      'Yours, with the days and exercises only the other one has.',
    ),
  ],
  _ => const [
    (ImportPick.merge, 'Each pair becomes one, with one history.'),
    (ImportPick.keepBoth, 'Each stays on its own.'),
  ],
};

/// What Import does, or [done] did, in one or two sentences; null for
/// nothing.
String? importSentence(ImportState state, {bool done = false}) {
  final merge = state.merge;
  String counts(Map<ImportKind, int> counts) => listed([
    for (final kind in ImportKind.values.reversed)
      if (counts[kind] case final n? when n > 0) countOf(kind, n),
  ]);
  final adds = counts({
    ImportKind.workout: merge.sessions.length,
    ImportKind.split: merge.splits.length,
    ImportKind.exercise: merge.exercises.length,
    ImportKind.gym: merge.gyms.length,
  });
  int merged(ImportKind kind) => state
      .questionsOf(kind)
      .where((question) => question.pick == ImportPick.merge)
      .length;
  final merges = counts({
    for (final kind in ImportKind.values) kind: merged(kind),
  });
  final replaces = [
    for (final question in merge.questions)
      if (question case SplitQuestion(pick: ImportPick.theirs, :final mine))
        mine.title,
  ];
  // Those that were merged are said already.
  final mergedGyms = <int>{};
  final mergedExercises = <int>{};
  for (final question in merge.questions) {
    if (question.pick != ImportPick.merge) continue;
    switch (question) {
      case GymQuestion(:final mine):
        mergedGyms.add(mine.id);
      case ExerciseQuestion(:final mine):
        mergedExercises.add(mine.id);
      case SplitQuestion() || WorkoutQuestion():
    }
  }
  final details = counts({
    ImportKind.gym: merge.updatedGyms
        .where((gym) => !mergedGyms.contains(gym.id))
        .length,
    ImportKind.exercise: merge.changedExercises
        .where((exercise) => !mergedExercises.contains(exercise.id))
        .length,
  });
  final sentences = [
    if (adds.isNotEmpty) '${done ? 'Added' : 'Adds'} $adds.',
    if (merges.isNotEmpty) '${done ? 'Merged' : 'Merges'} $merges.',
    if (merge.changedSessions.isNotEmpty)
      '${done ? 'Changed' : 'Changes'} '
          '${countOf(ImportKind.workout, merge.changedSessions.length)}.',
    if (replaces.isNotEmpty)
      '${done ? 'Replaced' : 'Replaces'} your '
          '${replaces.length > 2 ? countOf(ImportKind.split, replaces.length) : listed(replaces)}.',
    if (details.isNotEmpty) '${done ? 'Added' : 'Adds'} details to $details.',
    if (state.settings) "${done ? 'Took' : 'Uses'} the backup's settings.",
  ];
  return sentences.isEmpty ? null : sentences.join(' ');
}

/// What importing takes away for good, a sentence each: [drafts] are the
/// splits with edits that were never saved.
List<String> importLosses(ImportState state, {required Set<int> drafts}) {
  final merge = state.merge;
  final replaced = [
    for (final question in merge.questions)
      if (question case SplitQuestion(pick: ImportPick.theirs, :final mine))
        mine.title,
  ];
  final parts = [
    for (final question in merge.questions)
      if (question case SplitQuestion(mergesOverMine: true, :final mine))
        mine.title,
  ];
  final numbers = merge.questions
      .where((question) => question is WorkoutQuestion && question.replacesMine)
      .length;
  final edited = [
    for (final split in merge.changedSplits)
      if (drafts.contains(split.id)) split.title,
  ];
  String names(List<String> titles) => titles.length > 2
      ? countOf(ImportKind.split, titles.length)
      : listed(titles);
  return [
    if (replaced.isNotEmpty)
      'Your ${replaced.length == 1 ? 'plan' : 'plans'} of ${names(replaced)} '
          '${replaced.length == 1 ? 'is' : 'are'} replaced.',
    if (parts.isNotEmpty)
      'Parts of your ${names(parts)} are replaced or removed.',
    if (numbers > 0)
      "The backup's numbers replace yours in ${plural('workout', numbers)}.",
    if (edited.isNotEmpty)
      'Your unsaved changes to ${names(edited)} are discarded.',
    if (state.settings && !state.isNew)
      'Your settings, graphs and training blocks are replaced.',
  ];
}
