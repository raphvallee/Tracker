import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/models/workout_set.dart';
import 'package:tracker/domain/services/exercise_library.dart' show muscleLabel;
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/segmented_control.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/import/view_models/import_cubit.dart';
import 'package:tracker/ui/import/widgets/import_words.dart';
import 'package:tracker/utils/text_limit_formatter.dart';

/// A line of an [ImportTable]. With an [id], a side can be chosen for it.
typedef _Line = ({
  String label,
  String mine,
  String theirs,
  Object? id,
  bool takesTheirs,
});

/// What is here next to what the file has, line by line: only what tells the
/// two apart. With [onTake] each line that can be chosen is two buttons.
///
/// A sliver: two plans can differ in hundreds of lines, and only those in view
/// are built.
class ImportTable extends StatelessWidget {
  const ImportTable({
    super.key,
    required this.question,
    required this.shared,
    this.onTake,
  });

  final ImportQuestion question;
  final bool shared;
  final void Function(Object line, bool theirs)? onTake;

  static const _missing = 'Not in it';

  List<_Line> _lines(BuildContext context) {
    _Line fact(String label, String mine, String theirs) => (
      label: label,
      mine: mine,
      theirs: theirs,
      id: null,
      takesTheirs: false,
    );
    String day(DateTime? date) =>
        date == null ? 'Never' : shortDateLabel(date, dateFormatOf(context));
    String note(String? text) =>
        (text ?? '').trim().isEmpty ? 'None' : text!.trim();
    switch (question) {
      case GymQuestion(
        :final mine,
        :final theirs,
        :final myUse,
        :final theirUse,
      ):
        return [
          fact('Description', note(mine.description), note(theirs.description)),
          fact('Workouts', '${myUse.workouts}', '${theirUse.workouts}'),
          fact('Last trained', day(myUse.last), day(theirUse.last)),
        ];
      case ExerciseQuestion(:final mine, :final theirs) when shared:
        String muscles(Exercise e) =>
            listed([for (final m in e.primaryMuscle) muscleLabel(m)]);
        String equipment(Exercise e) =>
            listed([for (final part in e.equipment) part.displayName]);
        return [
          fact('Name', mine.title, theirs.title),
          fact('Muscles', note(muscles(mine)), note(muscles(theirs))),
          fact('Equipment', equipment(mine), equipment(theirs)),
        ];
      case ExerciseQuestion(
        :final mine,
        :final theirs,
        :final myUse,
        :final theirUse,
      ):
        String best(WorkoutSet? set) => set == null
            ? 'None'
            : setLabel(context, set.weight, set.reps, timed: mine.timed);
        return [
          fact('Name', mine.title, theirs.title),
          fact('Sets', '${myUse.sets}', '${theirUse.sets}'),
          fact(
            mine.timed ? 'Longest hold' : 'Heaviest set',
            best(myUse.best),
            best(theirUse.best),
          ),
          fact('Last trained', day(myUse.last), day(theirUse.last)),
        ];
      case SplitQuestion(:final comparison):
        return [
          for (final line in comparison.lines)
            (
              label: line.label,
              mine: line.mine ?? _missing,
              theirs: line.theirs ?? _missing,
              id: line.id,
              takesTheirs: line.takesTheirs,
            ),
        ];
      case WorkoutQuestion(:final lines):
        return [
          for (final line in lines)
            (
              label: lineLabel(line),
              mine: switch (line.mine) {
                final set? => setText(context, line, set),
                null => _missing,
              },
              theirs: setText(context, line, line.theirs),
              id: line.id,
              takesTheirs: line.takesTheirs,
            ),
        ];
    }
  }

  /// What the lines leave out.
  String? get _rest {
    switch (question) {
      case SplitQuestion(:final comparison):
        final same = switch (comparison.same) {
          0 => null,
          1 => '1 exercise is the same.',
          final n => '$n exercises are the same.',
        };
        // A merge has no line for it, so it is said.
        final order = comparison.reordered
            ? onTake == null
                  ? 'The order is not.'
                  : 'The order and the supersets stay yours.'
            : null;
        return switch ((same, order)) {
          (null, null) => null,
          (final same?, final order?) => '$same $order',
          _ => same ?? order,
        };
      case WorkoutQuestion(:final same) when same > 0:
        return same == 1 ? '1 set is the same.' : '$same sets are the same.';
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final small = theme.typography.body.xs.copyWith(
      color: theme.colors.mutedForeground,
      height: 1.35,
    );
    final lines = _lines(context);
    Widget sides(Widget mine, Widget theirs) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: mine),
        const SizedBox(width: 8),
        Expanded(child: theirs),
      ],
    );
    final head = theme.typography.body.xs.copyWith(fontWeight: FontWeight.w600);
    // Two columns leave large text a word per line: each side then takes
    // the whole width, named in front instead of over its column.
    final tight = isTightOf(context);
    final named = tight ? _namesWidth(context, small) : null;
    return SliverMainAxisGroup(
      slivers: <Widget>[
        if (lines.isNotEmpty && !tight)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: sides(
                Text('Mine', style: head),
                Text(theirSide(shared: shared), style: head),
              ),
            ),
          ),
        SliverList.builder(
          itemCount: lines.length,
          itemBuilder: (context, i) => Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: theme.colors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: <Widget>[
                Text(lines[i].label, style: small),
                if (named == null)
                  sides(
                    _cell(context, lines[i], theirs: false),
                    _cell(context, lines[i], theirs: true),
                  )
                else ...[
                  _cell(context, lines[i], theirs: false, named: named),
                  if (onTake != null && lines[i].id != null)
                    const SizedBox(height: 4),
                  _cell(context, lines[i], theirs: true, named: named),
                ],
              ],
            ),
          ),
        ),
        if (_rest case final rest?)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: lines.isEmpty ? 0 : 4),
              child: Text(rest, style: small),
            ),
          ),
      ],
    );
  }

  /// How wide the names of the two sides are, the wider one.
  double _namesWidth(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    var widest = 0.0;
    for (final name in ['Mine', theirSide(shared: shared)]) {
      painter
        ..text = TextSpan(
          text: name,
          style: MediaQuery.boldTextOf(context)
              ? style.copyWith(fontWeight: FontWeight.bold)
              : style,
        )
        ..layout();
      widest = math.max(widest, painter.width);
    }
    painter.dispose();
    return widest.ceilToDouble() + 12;
  }

  /// One side's value. With [named] it says in front whose it is, in that
  /// much room.
  Widget _cell(
    BuildContext context,
    _Line line, {
    required bool theirs,
    double? named,
  }) {
    final theme = context.theme;
    final colors = theme.colors;
    final value = theirs ? line.theirs : line.mine;
    final take = onTake;
    final id = line.id;
    Widget withName(Widget value) => named == null
        ? value
        : Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              SizedBox(
                width: named,
                child: Text(
                  theirs ? theirSide(shared: shared) : 'Mine',
                  maxLines: 1,
                  style: theme.typography.body.xs.copyWith(
                    color: colors.mutedForeground,
                    height: 1.35,
                  ),
                ),
              ),
              Expanded(child: value),
            ],
          );
    if (take == null || id == null) {
      final same = line.mine == line.theirs;
      return withName(
        Text(
          value,
          style: theme.typography.body.sm.copyWith(
            fontWeight: FontWeight.w500,
            color: same ? colors.mutedForeground : null,
            height: 1.35,
          ),
        ),
      );
    }
    final chosen = line.takesTheirs == theirs;
    return FTappable(
      selected: chosen,
      semanticsInMutuallyExclusiveGroup: true,
      semanticsLabel:
          '${line.label}, ${theirs ? theirSide(shared: shared) : 'mine'}: '
          '$value',
      excludeSemantics: true,
      onPress: chosen
          ? () {}
          : () {
              Haptics.tick();
              take(id, theirs);
            },
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.press),
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: chosen ? colors.foreground : colors.border,
            width: 1.5,
          ),
        ),
        child: withName(
          Text(
            value,
            textAlign: named == null ? TextAlign.center : TextAlign.start,
            style: theme.typography.body.sm.copyWith(
              fontWeight: chosen ? FontWeight.w600 : FontWeight.w400,
              color: chosen ? null : colors.mutedForeground,
              height: 1.35,
            ),
          ),
        ),
      ),
    );
  }
}

/// One of a few answers, with what comes of it.
typedef ImportOption<T> = ({
  T value,
  String label,
  String result,
  bool chosen,
  bool red,
});

/// The answers as rows of a card; a tap on one answers.
class ImportOptions<T> extends StatelessWidget {
  const ImportOptions({
    super.key,
    required this.options,
    required this.onChoose,
  });

  final List<ImportOption<T>> options;
  final ValueChanged<T> onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ItemCard(
      divider: .full,
      children: <FItemMixin>[
        for (final option in options)
          FItem(
            selected: option.chosen,
            semanticsInMutuallyExclusiveGroup: true,
            title: Text(
              option.label,
              softWrap: true,
              overflow: TextOverflow.visible,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              option.result,
              softWrap: true,
              overflow: TextOverflow.visible,
              style: TextStyle(
                height: 1.35,
                color: option.red ? theme.colors.error : null,
              ),
            ),
            suffix: option.chosen
                ? const AppIcon(FLucideIcons.check)
                : const SizedBox(width: 16),
            onPress: () {
              Haptics.tick();
              onChoose(option.value);
            },
          ),
      ],
    );
  }
}

/// The answers to [question]. One is [chosen] once it was given, or in a
/// sheet, where what happens without one is marked too.
List<ImportOption<ImportPick>> optionsFor(
  ImportQuestion question, {
  required bool shared,
  required bool chosen,
}) => [
  for (final pick in question.options)
    (
      value: pick,
      label: answerLabel(question, pick, shared: shared),
      result: pickResult(question, pick, shared: shared),
      chosen:
          chosen &&
          pick == question.pick &&
          !(question is WorkoutQuestion && question.mixed),
      red: question is SplitQuestion && pick == ImportPick.theirs,
    ),
];

/// Whether the lines of [question] are chosen one by one as it stands.
bool choosesLines(ImportQuestion question) => switch (question) {
  SplitQuestion() => question.pick == ImportPick.merge,
  WorkoutQuestion(:final lines) => lines.length > 1,
  _ => false,
};

/// A question as a row: what it is about, why it is asked and what is done
/// with it. A tap opens it in a sheet.
class ImportQuestionRow extends StatelessWidget with FItemMixin {
  const ImportQuestionRow({
    super.key,
    required this.cubit,
    required this.question,
    this.asked = false,
  });

  final ImportCubit cubit;
  final ImportQuestion question;

  /// Whether it is just being asked, so that what happens without an answer
  /// says nothing yet.
  final bool asked;

  @override
  Widget build(BuildContext context) => ImportRow(
    icon: iconOf(question.kind),
    title: questionName(context, question),
    subtitle: questionReason(context, question),
    value: asked && !cubit.state.isAnswered(question.item)
        ? null
        : chosenLabel(question, shared: cubit.state.incoming.shared),
    answered: cubit.state.isAnswered(question.item),
    onPress: () => showImportChoice(context, cubit, question.item),
  );
}

/// A row that ends with what was chosen for it: on a line of its own, since
/// names leave no room beside them.
class ImportRow extends StatelessWidget with FItemMixin {
  const ImportRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.answered,
    required this.onPress,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? value;

  /// Whether [value] was chosen, and not only what happens without an answer.
  final bool answered;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final size = theme.typography.body.md.fontSize;
    return FItem.raw(
      onPress: onPress,
      child: Row(
        children: <Widget>[
          AppIcon(icon, size: size, color: muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: <Widget>[
                Text(title, softWrap: true, overflow: TextOverflow.visible),
                Text(
                  subtitle,
                  softWrap: true,
                  overflow: TextOverflow.visible,
                  style: theme.typography.body.xs.copyWith(
                    color: muted,
                    height: 1.35,
                  ),
                ),
                if (value case final value?)
                  Row(
                    spacing: 4,
                    children: <Widget>[
                      if (answered) AppIcon(FLucideIcons.check, size: size),
                      Expanded(
                        child: Text(
                          value,
                          style: theme.typography.body.sm.copyWith(
                            color: answered ? null : muted,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppIcon(FLucideIcons.chevronRight, size: size, color: muted),
        ],
      ),
    );
  }
}

/// Everything there is to choose about [item], in a sheet. Closed without
/// Done, it is as it was before.
Future<void> showImportChoice(
  BuildContext context,
  ImportCubit cubit,
  ImportItem item,
) async {
  final before = cubit.state.choices;
  final done = await showFSheet<bool>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.9,
    builder: builtOnce((_) => _ChoiceSheet(cubit: cubit, item: item)),
  );
  if (done != true && !cubit.isClosed) cubit.restore(before);
}

class _ChoiceSheet extends StatefulWidget {
  const _ChoiceSheet({required this.cubit, required this.item});

  final ImportCubit cubit;
  final ImportItem item;

  @override
  State<_ChoiceSheet> createState() => _ChoiceSheetState();
}

class _ChoiceSheetState extends State<_ChoiceSheet> {
  late final TextEditingController _name = TextEditingController(
    text: _nameNow,
  );

  String get _nameNow => switch (widget.cubit.state.questionOf(widget.item)) {
    GymQuestion(:final name) ||
    ExerciseQuestion(:final name) ||
    SplitQuestion(:final name) => name,
    _ => '',
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _choose(ImportPick pick) {
    widget.cubit.answer([widget.item], pick);
    _name.text = _nameNow;
  }

  /// The name is taken when it is typed out, not letter by letter: every
  /// change works the whole import out again.
  void _takeName() {
    if (_name.text.trim() == _nameNow) return;
    final question = widget.cubit.state.questionOf(widget.item);
    if (question != null) widget.cubit.name(question, _name.text);
    _name.text = _nameNow;
  }

  void _done(ImportQuestion question) {
    _takeName();
    if (!widget.cubit.state.isAnswered(widget.item)) {
      widget.cubit.answer([widget.item], question.pick);
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    // The field is a Material one; the sheet paints its own surface.
    return Material(
      type: MaterialType.transparency,
      child: BlocBuilder<ImportCubit, ImportState>(
        bloc: widget.cubit,
        builder: (context, state) {
          final question = state.questionOf(widget.item);
          // What it was about changed under it.
          if (question == null) return const SheetSurface(child: SizedBox());
          final shared = state.incoming.shared;
          final named =
              question is! WorkoutQuestion &&
              (question.pick == ImportPick.merge ||
                  question.pick == ImportPick.keepBoth);
          return SheetSurface.slivers(
            footer: AppButton(label: 'Done', onPress: () => _done(question)),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: RepaintBoundary(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      ImportLead(
                        title: questionTitle(question),
                        subtitle: questionSubtitle(context, question),
                      ),
                      const SizedBox(height: 16),
                      ImportOptions(
                        options: optionsFor(
                          question,
                          shared: shared,
                          chosen: true,
                        ),
                        onChoose: _choose,
                      ),
                      if (named) ...[
                        const SizedBox(height: 16),
                        FTextField(
                          control: FTextFieldControl.managed(controller: _name),
                          label: Text(
                            question.pick == ImportPick.merge
                                ? 'Name after merging'
                                : 'Name of the added one',
                          ),
                          inputFormatters: [TextLimitFormatter(maxNameLength)],
                          onTapOutside: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          onEditingComplete: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            _takeName();
                          },
                        ),
                      ],
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
              ImportTable(
                question: question,
                shared: shared,
                onTake: choosesLines(question)
                    ? (line, theirs) =>
                          widget.cubit.takeLine(question, line, theirs: theirs)
                    : null,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The question of a page or a sheet, and a line on what it is about.
class ImportLead extends StatelessWidget {
  const ImportLead({super.key, required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.typography.body.xl.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
        ),
        Text(
          subtitle,
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

/// Every question with its answer, to change once more. Many of one kind are
/// one row.
class ImportAnswers extends StatelessWidget {
  const ImportAnswers({super.key, required this.cubit, required this.state});

  /// More of a kind than this are one row.
  static const _few = 2;

  final ImportCubit cubit;
  final ImportState state;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      const ImportLead(
        title: 'Ready to import',
        subtitle: 'Tap one to change it.',
      ),
      const SizedBox(height: 16),
      ItemCard(
        divider: .full,
        children: <FItemMixin>[
          for (final kind in ImportKind.values)
            if (state.questionsOf(kind).length > _few)
              _groupRow(context, kind, state.questionsOf(kind))
            else
              for (final question in state.questionsOf(kind))
                ImportQuestionRow(cubit: cubit, question: question),
        ],
      ),
    ],
  );

  ImportRow _groupRow(
    BuildContext context,
    ImportKind kind,
    List<ImportQuestion> questions,
  ) {
    final shared = state.incoming.shared;
    final answered = questions.where((q) => state.isAnswered(q.item)).length;
    final labels = {
      for (final question in questions) chosenLabel(question, shared: shared),
    };
    return ImportRow(
      icon: iconOf(kind),
      title: countOf(kind, questions.length),
      subtitle: answered > 0 && answered < questions.length
          ? '$answered of ${questions.length} checked'
          : groupReason(kind),
      value: labels.length == 1 ? labels.single : 'Some of each',
      answered: answered == questions.length,
      onPress: () => openImportGroup(context, cubit, kind),
    );
  }
}

void openImportGroup(BuildContext context, ImportCubit cubit, ImportKind kind) {
  pushTo<void>(context, ImportGroupPage(cubit: cubit, kind: kind));
}

/// Every question of one kind, answered together or one at a time.
class ImportGroupPage extends StatelessWidget {
  const ImportGroupPage({super.key, required this.cubit, required this.kind});

  final ImportCubit cubit;
  final ImportKind kind;

  @override
  Widget build(BuildContext context) => BlocBuilder<ImportCubit, ImportState>(
    bloc: cubit,
    builder: (context, state) {
      final questions = state.questionsOf(kind);
      final picks = {
        for (final question in questions)
          question is WorkoutQuestion && question.mixed ? null : question.pick,
      };
      return CustomScrollView(
        slivers: <Widget>[
          CustomAppBar(context, title: countOf(kind, questions.length)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            sliver: SliverToBoxAdapter(
              child: MaxWidth(
                child: SegmentedControl<ImportPick?>(
                  segments: [
                    for (final (pick, _) in groupPicks(kind))
                      Segment(
                        pick,
                        pickLabel(pick, shared: state.incoming.shared),
                        semantics:
                            'All: '
                            '${pickLabel(pick, shared: state.incoming.shared)}',
                      ),
                  ],
                  value: picks.length == 1 ? picks.single : null,
                  onChange: (pick) => cubit.answer([
                    for (final question in questions) question.item,
                  ], pick!),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            // A card each, so that only those in view are built: a backup
            // can ask about hundreds of workouts.
            sliver: SliverList.separated(
              itemCount: questions.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) => MaxWidth(
                child: ItemCard(
                  children: [
                    ImportQuestionRow(cubit: cubit, question: questions[i]),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
