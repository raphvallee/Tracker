import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/data/services/data_transfer.dart';
import 'package:tracker/data/services/gym_factors.dart';
import 'package:tracker/domain/services/backup.dart';
import 'package:tracker/domain/services/import_choices.dart';
import 'package:tracker/ui/core/ui/animated_swap.dart';
import 'package:tracker/ui/core/ui/confirm_sheet.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/data_refresh.dart';
import 'package:tracker/ui/core/ui/haptics.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/import/view_models/import_cubit.dart';
import 'package:tracker/ui/import/widgets/import_question.dart';
import 'package:tracker/ui/import/widgets/import_words.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/splits/view_models/split_drafts_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';

/// Brings [incoming] in one step at a time: a page for each thing only the
/// person can tell, then everything as it stands. Nothing is written until
/// Import, and going back a step loses no answer.
class ImportFlow extends StatefulWidget {
  const ImportFlow({
    super.key,
    required this.incoming,
    required this.title,
    required this.importLabel,
    required this.overview,
    required this.onImported,
  });

  final Backup incoming;
  final String title;
  final String importLabel;

  /// The slivers of the steps that ask no question, the first and the last.
  final List<Widget> Function(
    BuildContext context,
    ImportCubit cubit,
    ImportState state,
  )
  overview;

  /// Once it is written, before the page closes.
  final void Function(
    BuildContext context,
    ImportState state,
    BackupMerge merge,
  )
  onImported;

  @override
  State<ImportFlow> createState() => _ImportFlowState();
}

class _ImportFlowState extends State<ImportFlow> with DataRefresh {
  ImportCubit? _cubit;
  bool _started = false;
  bool _failed = false;
  bool _saving = false;

  /// Whether the next answer is for the others of its kind too.
  bool _forOthers = false;

  /// An answer shows for a moment before its page gives way.
  Timer? _leaving;

  bool get _shared => widget.incoming.shared;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  @override
  void dispose() {
    _leaving?.cancel();
    unawaited(_cubit?.close());
    super.dispose();
  }

  // What is new and what looks alike follow what is here.
  @override
  List<Stream<void>> dataChanges(TrackerRepository repo) => [
    repo.exercises.watchChanges(),
    repo.splits.watchChanges(),
    if (!_shared) ...[repo.gyms.watchChanges(), repo.sessions.watchChanges()],
  ];

  @override
  Future<void> refreshData() async {
    final repo = RepositoryScope.maybeOf(context);
    // Its own import changes it all: the page is then on its way out.
    if (repo == null || _saving) return;
    final current = await readForAdding(repo, widget.incoming);
    if (!mounted || _saving) return;
    if (_cubit case final cubit?) {
      cubit.refresh(current);
    } else {
      setState(
        () => _cubit = ImportCubit(incoming: widget.incoming, current: current),
      );
    }
  }

  Future<void> _load() async {
    try {
      await refreshData();
    } catch (error, stackTrace) {
      AppLog.error('import-load', error, stackTrace);
      if (mounted) setState(() => _failed = true);
    }
  }

  void _go(VoidCallback go) {
    _leaving?.cancel();
    _forOthers = false;
    go();
  }

  void _goOn(ImportCubit cubit) {
    _leaving?.cancel();
    _leaving = Timer(Motion.of(context, Motion.state), () {
      if (mounted) _go(cubit.next);
    });
  }

  void _answer(ImportCubit cubit, ImportQuestion question, ImportPick pick) {
    cubit.answerWith(
      question,
      pick,
      _forOthers ? cubit.state.othersLike(question) : const [],
    );
    // A merged split still has its lines to choose.
    if (question is SplitQuestion && pick == ImportPick.merge) return;
    _goOn(cubit);
  }

  void _answerAll(ImportCubit cubit, ImportKind kind, ImportPick? pick) {
    if (pick == null) return _go(() => cubit.askOneByOne(kind));
    cubit.answer([
      for (final question in cubit.state.questionsOf(kind)) question.item,
    ], pick);
    _goOn(cubit);
  }

  /// Only this page: it may have been left while it saved, or another share
  /// may have opened over it.
  void _leave() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
  }

  Future<void> _import(ImportCubit cubit) async {
    final repo = RepositoryScope.maybeOf(context);
    if (repo == null || _saving) return;
    // The running workout is not stored yet, so nothing here can see it.
    if (!_shared && context.read<WorkoutCubit>().state.isInProgress) {
      showFailureToast(
        context,
        'A workout is running',
        description: 'Finish or discard it first, then restore.',
      );
      return;
    }
    final state = cubit.state;
    final drafts = context.read<SplitDraftsCubit>();
    final settings = SettingsCubit.maybeOf(context);
    final losses = importLosses(state, drafts: {...drafts.state.entries.keys});
    if (losses.isNotEmpty) {
      final confirmed = await showConfirmSheet(
        context,
        title: 'Replace what is here?',
        message: '${losses.join(' ')} This cannot be undone.',
        confirmLabel: 'Import and replace',
        cancelLabel: 'Go back',
        tone: ConfirmTone.destructive,
      );
      if (!confirmed || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final merge = await restoreByAdding(
        repo,
        widget.incoming,
        choices: state.choices,
      );
      // An edit of the plan before the import would be saved over it.
      for (final split in merge.changedSplits) {
        drafts.discard(split.id);
      }
      if (widget.incoming.settings case final saved? when state.settings) {
        settings?.restoreAdded(saved, merge);
      }
      // The factors the file carries may be older than its workouts.
      if (!_shared) {
        unawaited(
          refreshGymFactors(repo).catchError(
            (Object error, StackTrace stack) =>
                AppLog.error('gym-factors', error, stack),
          ),
        );
      }
      if (!mounted) return;
      widget.onImported(context, state, merge);
      _leave();
    } catch (error, stackTrace) {
      AppLog.error('import', error, stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      showFailureToast(
        context,
        'Could not import the ${_shared ? 'split' : 'backup'}.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _cubit;
    if (cubit == null) {
      return CustomScrollView(
        slivers: <Widget>[
          CustomAppBar(context, title: widget.title),
          if (_failed)
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverToBoxAdapter(
                child: MaxWidth(
                  child: LoadError(
                    what: 'your data',
                    onRetry: refreshData,
                    note: 'Nothing was imported.',
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return BlocBuilder<ImportCubit, ImportState>(
      bloc: cubit,
      builder: (context, state) => PopScope(
        canPop: state.index == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_saving) _go(cubit.back);
        },
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: <Widget>[
              CustomScrollView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                slivers: <Widget>[
                  CustomAppBar(
                    context,
                    title: widget.title,
                    actionButton: state.isLast
                        ? null
                        : (
                            title: 'Skip all',
                            onPressed: () => _go(cubit.skipToEnd),
                          ),
                  ),
                ],
              ),
              if (state.steps.length > 1)
                MaxWidth(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: _Progress(
                      step: state.index + 1,
                      of: state.steps.length,
                    ),
                  ),
                ),
              Expanded(
                child: AnimatedSwap(
                  fills: true,
                  child: _page(cubit, state, constraints.maxWidth),
                ),
              ),
              SafeArea(
                top: false,
                child: MaxWidth(
                  child: ConstrainedBox(
                    // Large text leaves the question in view: the answers
                    // scroll on their own.
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight * 0.6,
                    ),
                    child: _dock(cubit, state),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(ImportCubit cubit, ImportState state, double width) {
    // As wide as [MaxWidth] lets the rest of the page be.
    final side = math.max(16.0, (width - MaxWidth.defaultMaxWidth) / 2 + 16);
    return CustomScrollView(
      key: ValueKey(state.step),
      slivers: <Widget>[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 8, side, 24),
          sliver: SliverMainAxisGroup(
            slivers: switch (state.step.type) {
              ImportStepType.what ||
              ImportStepType.ready => widget.overview(context, cubit, state),
              ImportStepType.group => [
                SliverToBoxAdapter(
                  child: _GroupBody(cubit: cubit, kind: state.step.kind!),
                ),
              ],
              ImportStepType.question => [
                SliverToBoxAdapter(
                  child: _QuestionBody(
                    cubit: cubit,
                    question: _question(state),
                  ),
                ),
              ],
            },
          ),
        ),
      ],
    );
  }

  ImportQuestion _question(ImportState state) =>
      state.questionOf((kind: state.step.kind!, id: state.step.id))!;

  Widget _dock(ImportCubit cubit, ImportState state) {
    switch (state.step.type) {
      case ImportStepType.group:
        final kind = state.step.kind!;
        final questions = state.questionsOf(kind);
        bool all(ImportPick pick) => questions.every(
          (question) =>
              state.isAnswered(question.item) &&
              question.pick == pick &&
              !(question is WorkoutQuestion && question.mixed),
        );
        return _Dock(
          key: ValueKey(state.step),
          child: ImportOptions<ImportPick?>(
            options: [
              for (final (pick, result) in groupPicks(kind))
                (
                  value: pick,
                  label: pick == ImportPick.merge
                      ? 'Merge all'
                      : '${pickLabel(pick, shared: _shared)} for all',
                  result: result,
                  chosen: all(pick),
                  red: false,
                ),
              (
                value: null,
                label: 'Go one by one',
                result: '${questions.length} short questions.',
                chosen: false,
                red: false,
              ),
            ],
            onChoose: (pick) => _answerAll(cubit, kind, pick),
          ),
        );
      case ImportStepType.question:
        final question = _question(state);
        final item = question.item;
        final others = state.othersLike(question);
        // Some lines were chosen, so no answer is the only one left to give.
        final lineByLine =
            state.isAnswered(item) &&
            (question is SplitQuestion && question.pick == ImportPick.merge ||
                (state.choices.sides[item]?.isNotEmpty ?? false));
        if (lineByLine) {
          return _Dock(
            key: ValueKey((state.step, lineByLine)),
            child: _Buttons(
              secondary: 'Other choices',
              onSecondary: () => cubit.unanswer(item),
              primary: 'Next',
              onPrimary: () => _go(cubit.next),
            ),
          );
        }
        return _Dock(
          key: ValueKey((state.step, lineByLine)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (others.isNotEmpty)
                _ForOthers(
                  label: others.length == 1
                      ? 'Same answer for the other ${question.kind.name}'
                      : 'Same answer for the other '
                            '${countOf(question.kind, others.length)}',
                  value: _forOthers,
                  onChange: (value) => setState(() => _forOthers = value),
                ),
              ImportOptions<ImportPick>(
                options: optionsFor(
                  question,
                  shared: _shared,
                  chosen: state.isAnswered(item),
                ),
                onChoose: (pick) => _answer(cubit, question, pick),
              ),
            ],
          ),
        );
      case ImportStepType.what || ImportStepType.ready:
        if (!state.isLast) {
          return _Dock(
            key: ValueKey(state.step),
            child: FButton(
              onPress: () => _go(cubit.next),
              child: const Text('Next'),
            ),
          );
        }
        final theme = context.theme;
        final something = state.hasSomething;
        return _Dock(
          key: ValueKey(state.step),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // A shared split shows itself.
              if (!_shared || !something)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    importSentence(state) ?? 'Nothing will be imported.',
                    textAlign: TextAlign.center,
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.mutedForeground,
                      height: 1.35,
                    ),
                  ),
                ),
              if (!something)
                FButton(onPress: _leave, child: const Text('Done'))
              else if (_shared)
                _Buttons(
                  secondary: 'Cancel',
                  onSecondary: _saving ? null : _leave,
                  primary: widget.importLabel,
                  onPrimary: _saving ? null : () => _import(cubit),
                  primaryFlex: 2,
                )
              else
                FButton(
                  onPress: _saving ? null : () => _import(cubit),
                  child: Text(widget.importLabel),
                ),
            ],
          ),
        );
    }
  }
}

/// How far along the steps are.
class _Progress extends StatelessWidget {
  const _Progress({required this.step, required this.of});

  /// From here on, one bar: more parts would be dots.
  static const _parts = 14;

  final int step;
  final int of;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final duration = Motion.of(context, Motion.state);
    BoxDecoration bar(Color color) =>
        BoxDecoration(color: color, borderRadius: BorderRadius.circular(2));
    return Semantics(
      label: 'Step $step of $of',
      liveRegion: true,
      child: SizedBox(
        width: double.infinity,
        height: 4,
        child: of > _parts
            ? DecoratedBox(
                decoration: bar(colors.secondary),
                child: AnimatedFractionallySizedBox(
                  duration: duration,
                  curve: Motion.enter,
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: step / of,
                  child: DecoratedBox(decoration: bar(colors.foreground)),
                ),
              )
            : Row(
                spacing: 4,
                children: <Widget>[
                  for (var i = 1; i <= of; i++)
                    Expanded(
                      child: AnimatedContainer(
                        duration: duration,
                        decoration: bar(
                          i <= step ? colors.foreground : colors.secondary,
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// What a step offers in thumb reach, for the one before it.
class _Dock extends StatelessWidget {
  const _Dock({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: child,
  );
}

class _Buttons extends StatelessWidget {
  const _Buttons({
    required this.secondary,
    required this.onSecondary,
    required this.primary,
    required this.onPrimary,
    this.primaryFlex = 1,
  });

  /// How many times as wide the primary one is.
  final int primaryFlex;
  final String secondary;
  final VoidCallback? onSecondary;
  final String primary;
  final VoidCallback? onPrimary;

  /// Large text gives back what does not fit.
  static Widget _fitting(String text) => Flexible(
    child: FittedBox(fit: BoxFit.scaleDown, child: Text(text)),
  );

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: <Widget>[
      Expanded(
        child: FButton(
          variant: .outline,
          onPress: onSecondary,
          child: _fitting(secondary),
        ),
      ),
      Expanded(
        flex: primaryFlex,
        child: FButton(onPress: onPrimary, child: _fitting(primary)),
      ),
    ],
  );
}

class _ForOthers extends StatelessWidget {
  const _ForOthers({
    required this.label,
    required this.value,
    required this.onChange,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChange;

  @override
  Widget build(BuildContext context) => FTappable(
    semanticsChecked: value,
    semanticsButton: false,
    onPress: () {
      Haptics.tick();
      onChange(!value);
    },
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        spacing: 12,
        children: <Widget>[
          ExcludeSemantics(
            child: IgnorePointer(
              child: FCheckbox(value: value, onChange: (_) {}),
            ),
          ),
          Expanded(
            child: Text(
              label,
              style: context.theme.typography.body.sm.copyWith(height: 1.35),
            ),
          ),
        ],
      ),
    ),
  );
}

class _QuestionBody extends StatelessWidget {
  const _QuestionBody({required this.cubit, required this.question});

  final ImportCubit cubit;
  final ImportQuestion question;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      ImportLead(
        title: questionTitle(question),
        subtitle: questionSubtitle(context, question),
      ),
      const SizedBox(height: 16),
      ImportTable(
        question: question,
        shared: cubit.state.incoming.shared,
        onTake: choosesLines(question)
            ? (line, theirs) => cubit.takeLine(question, line, theirs: theirs)
            : null,
      ),
    ],
  );
}

/// The first few of many questions, to see what they are like.
class _GroupBody extends StatelessWidget {
  const _GroupBody({required this.cubit, required this.kind});

  static const _shown = 4;

  final ImportCubit cubit;
  final ImportKind kind;

  @override
  Widget build(BuildContext context) {
    final questions = cubit.state.questionsOf(kind);
    final (:title, :about) = groupWords(kind, questions.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ImportLead(title: title, subtitle: about),
        const SizedBox(height: 16),
        ItemCard(
          divider: .full,
          children: <FItemMixin>[
            for (final question in questions.take(_shown))
              ImportQuestionRow(cubit: cubit, question: question, asked: true),
            FItem(
              title: Text('See all ${questions.length}'),
              suffix: const Icon(FLucideIcons.chevronRight),
              onPress: () => openImportGroup(context, cubit, kind),
            ),
          ],
        ),
      ],
    );
  }
}
