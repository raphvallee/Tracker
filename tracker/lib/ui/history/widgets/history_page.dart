import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph, RenderSliver;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/repositories/tracker_repository.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/workout_session.dart';
import 'package:tracker/domain/services/fuzzy_search.dart';
import 'package:tracker/domain/services/history_filter.dart';
import 'package:tracker/domain/services/rest_timer.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/domain/services/workout_dates.dart';
import 'package:tracker/routing/tab_navigation.dart';
import 'package:tracker/ui/core/ui/animated_reveal.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/date_format.dart';
import 'package:tracker/ui/core/ui/drawn_text.dart';
import 'package:tracker/ui/core/ui/kept_parts.dart';
import 'package:tracker/ui/core/ui/keyboard_inset.dart';
import 'package:tracker/ui/core/ui/load_error.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/motion.dart';
import 'package:tracker/ui/core/ui/personal_records.dart';
import 'package:tracker/ui/core/ui/relative_dates.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/stepped_rows.dart';
import 'package:tracker/ui/core/ui/training_block_scope.dart';
import 'package:tracker/ui/core/ui/weight_format.dart';
import 'package:tracker/ui/history/view_models/history_search.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';
import 'package:tracker/ui/workout/view_models/workout_cubit.dart';
import 'package:tracker/ui/workout/widgets/workout_entries.dart';

import 'calendar/history_calendar.dart';
import 'restore_strip.dart';
import 'search/filter_summary.dart';
import 'search/history_filter_sheet.dart';
import 'session_detail_page.dart';

/// Every finished workout, newest first, under its month. Rows are built
/// and read lazily: the first frame reads the ids and start times only, and
/// a page of sessions is read when its first row is built, so a long
/// history costs no more to open than a short one.
///
/// The search button turns the page into a search: a field that forgives
/// typos, and filters in one sheet. Only then is every workout read.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  static const _pageSize = 24;

  TrackerRepository? _repo;
  final List<StreamSubscription<void>> _changes = [];
  StreamSubscription<DateTime?>? _blockSub;

  /// When the current training block started at the last load; null reads
  /// everything.
  DateTime? _blockStart;

  /// Earlier (pre-block) workouts revealed from the divider row. Lasts
  /// while the page lives; a new block hides them again.
  bool _showEarlier = false;

  /// What the next read is asked for; [_showEarlier] is what the rows on
  /// screen are, and only follows once that read worked.
  bool _wantsEarlier = false;

  /// Workouts before the block, from the unscoped timeline (a cheap
  /// property query): what "Show N earlier workouts" offers.
  int _earlierCount = 0;

  /// Workouts at or after the block start in the timeline currently shown.
  int _blockCount = 0;

  bool _didLoad = false;

  /// Whether this tab is the one shown; null outside a tab.
  ValueListenable<bool>? _tab;

  bool get _active => _tab?.value ?? true;

  bool _stale = false;

  /// Why the last read failed. The rows read before it stay.
  Object? _error;

  Map<int, String> _gymNames = const {};
  List<int> _ids = const [];
  WorkoutDateIndex _index = WorkoutDateIndex(const []);

  /// Sessions read so far, by page of [_pageSize] rows.
  final Map<int, List<WorkoutSession?>> _pages = {};

  /// Pages of rows that could not be read. [_load] tries them again: left to
  /// the rows, its success would take the error away for a frame each time.
  final Set<int> _unreadPages = {};

  /// Exercise names of the sessions read so far.
  final Map<int, String> _names = {};

  final ScrollController _scroll = ScrollController();

  /// The rows and the search bar, as last built.
  final KeptParts _kept = KeptParts();

  /// The rows of the list built frame by frame as the page is.
  List<int> _firstSteps = const [];

  /// The results built frame by frame when search shows others, and which
  /// time that was.
  List<int> _steps = const [];
  int _run = 0;

  /// The row a calendar jump landed on, marked for a moment.
  int? _marked;
  Timer? _unmark;

  // Search: off until the search button is tapped.
  bool _searching = false;
  HistorySearchData _search = HistorySearchData.empty;
  Object? _searchError;
  final TextEditingController _queryText = TextEditingController();
  FuzzyQuery _query = FuzzyQuery('');

  /// The text [_query] was made from.
  String _searched = '';
  HistoryFilter _filter = HistoryFilter.none;

  /// The workouts search shows, newest first, and their dates.
  List<HistoryEntry> _results = const [];
  WorkoutDateIndex _resultDates = WorkoutDateIndex(const []);

  /// The name the search reads as ("Squat" for "sqaut"), when it is one.
  String? _readsAs;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tab ??= TabVisibilityScope.shownOf(context)?..addListener(_onTab);
    // RepositoryScope is an inherited widget, so read it here (after initState).
    if (!_didLoad) {
      _didLoad = true;
      _repo = RepositoryScope.maybeOf(context);
      if (_repo case final repo?) {
        _changes
          ..add(
            repo.sessions.watchChanges().listen(
              (_) => _onDataChanged(),
              onError: _onLoadError,
            ),
          )
          // Splits and their days can be renamed. Only search names them,
          // and opening it reads them again.
          ..add(
            repo.splits.watchChanges().listen((_) {
              if (_searching) _onDataChanged();
            }, onError: _onLoadError),
          )
          // Exercises and gyms can be renamed.
          ..add(
            repo.exercises.watchChanges().listen(
              (_) => _onDataChanged(),
              onError: _onLoadError,
            ),
          )
          ..add(
            repo.gyms.watchChanges().listen(
              (_) => _onGymsChanged(repo),
              onError: _onLoadError,
            ),
          );
      }
      // A new (or undone) block re-scopes the list (and search, if open).
      _blockSub = SettingsCubit.maybeOf(context)?.stream
          .map((state) => state.blockStart)
          .distinct()
          .listen((start) {
            if (start == _blockStart && _error == null) return;
            if (start != _blockStart) _wantsEarlier = false;
            if (!_active) {
              _stale = true;
              return;
            }
            if (!mounted) return;
            _reload();
          });
      // Synchronous reads, so the very first frame already shows the list
      // instead of a loading spinner.
      _load();
      // Built before it is first opened: a few rows a frame.
      if (!_active) _firstSteps = const [0, 3, 6, 9, 12];
    }
  }

  /// Shown again: catch up on saves made meanwhile, or retry a failed read.
  void _onTab() {
    if (!_active || !(_stale || _error != null || _searchError != null)) {
      return;
    }
    _reload();
  }

  @override
  void dispose() {
    _tab?.removeListener(_onTab);
    for (final changes in _changes) {
      unawaited(changes.cancel());
    }
    unawaited(_blockSub?.cancel() ?? Future.value());
    _unmark?.cancel();
    _scroll.dispose();
    _queryText.dispose();
    super.dispose();
  }

  /// Every saved workout also writes the gyms' machine factors: only their
  /// names show here.
  void _onGymsChanged(TrackerRepository repo) {
    if (_active && mapEquals(_readGymNames(repo), _gymNames)) return;
    _onDataChanged();
  }

  static Map<int, String> _readGymNames(TrackerRepository repo) => {
    for (final gym in repo.gyms.getAllSync()) gym.id: gym.name,
  };

  void _onDataChanged() {
    // History is built ahead of time while hidden: defer the reload to when
    // the tab is shown instead of rebuilding offstage on every save.
    if (!_active) {
      _stale = true;
      return;
    }
    _reload();
  }

  void _reload() => setState(() {
    _load();
    if (_searching) _readSearch();
  });

  void _onLoadError(Object error, StackTrace stackTrace) {
    AppLog.error('history', error, stackTrace);
    if (mounted) setState(() => _error = error);
  }

  void _load() {
    _stale = false;
    _kept.clear();
    final repo = _repo;
    if (repo == null) return;
    try {
      // Nothing on screen changes until every read worked.
      final gymNames = _readGymNames(repo);
      final blockStart = blockStartOf(context);
      final showEarlier = _wantsEarlier && blockStart != null;
      // Unscoped, the timeline (two property queries) also says how many
      // workouts precede the block.
      final all = repo.sessions.getTimelineSync();
      final timeline = blockStart == null || showEarlier
          ? all
          : repo.sessions.since(blockStart).getTimelineSync();
      final count = math.min(timeline.ids.length, timeline.starts.length);
      for (final page in _unreadPages) {
        final sessions = repo.sessions.getByIdsSync(
          _idsOfPage(page, timeline.ids),
        );
        repo.exercises.getTitlesSync({
          for (final session in sessions)
            if (session != null)
              for (final set in session.sets) set.exerciseId,
        });
      }
      final earlier = blockStart == null
          ? 0
          : all.starts.where((start) => start.isBefore(blockStart)).length;
      _gymNames = gymNames;
      _blockStart = blockStart;
      _wantsEarlier = _showEarlier = showEarlier;
      _ids = timeline.ids.sublist(0, count);
      _index = WorkoutDateIndex(timeline.starts.sublist(0, count));
      _earlierCount = earlier;
      _blockCount = showEarlier ? count - earlier : count;
      _pages.clear();
      _unreadPages.clear();
      _names.clear();
      _error = null;
    } on Object catch (error, stackTrace) {
      AppLog.error('history', error, stackTrace);
      _error = error;
    }
  }

  // Search reads every workout once, when it opens, and again after a
  // save; each keystroke and filter change only runs over what was read.

  /// Search is about to show other results: the rows over the keyboard come
  /// at once, the ones under it a frame later.
  void _replaceRows() {
    final media = mediaNow(context);
    final row = _metrics(context).row;
    // Under the search bar, which is at least this tall.
    final over = media.padding.top + 48;
    int rowsIn(double height) => math.max(1, ((height - over) / row).ceil());
    _run++;
    _steps = [
      rowsIn(media.size.height - media.viewInsets.bottom),
      rowsIn(media.size.height),
    ];
  }

  void _openSearch() {
    _steps = const [];
    setState(() {
      _searching = true;
      _readSearch();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _closeSearch() {
    _kept.clear();
    setState(() {
      _searching = false;
      _search = HistorySearchData.empty;
      _queryText.clear();
      _query = FuzzyQuery('');
      _searched = '';
      _searchError = null;
      _filter = HistoryFilter.none;
      _results = const [];
      _resultDates = WorkoutDateIndex(const []);
      _readsAs = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _readSearch() {
    final repo = _repo;
    if (repo == null) return;
    _kept.clear();
    try {
      // Search follows what the list shows: the block, until the earlier
      // workouts are revealed.
      _search = HistorySearchData.read(
        repo,
        blockStart: _showEarlier ? null : _blockStart,
      );
      _searchError = null;
    } on Object catch (error, stackTrace) {
      AppLog.error('history', error, stackTrace);
      _searchError = error;
    }
    _refilter();
  }

  void _refilter() {
    _results = searchHistory(
      _search.entries,
      query: _query,
      filter: _filter,
      now: DateTime.now(),
    );
    _resultDates = WorkoutDateIndex([
      for (final entry in _results) entry.start,
    ]);
    _readsAs = nameQueryReadsAs(_query, _search.names);
  }

  void _onQueryChanged(String text) {
    // Also told when only the caret moved.
    if (text == _searched) return;
    _replaceRows();
    setState(() {
      _searched = text;
      _query = FuzzyQuery(text);
      _refilter();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _setFilter(HistoryFilter filter) {
    _replaceRows();
    setState(() {
      _filter = filter;
      _refilter();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _openFilters({FilterPart? focus}) async {
    final picked = await showHistoryFilterSheet(
      context,
      data: _search,
      filter: _filter,
      focus: focus,
      countOf: (filter) => searchHistory(
        _search.entries,
        query: _query,
        filter: filter,
        now: DateTime.now(),
      ).length,
    );
    if (picked == null || !mounted) return;
    _setFilter(picked);
  }

  void _clearSearch() {
    _replaceRows();
    _queryText.clear();
    setState(() {
      _query = FuzzyQuery('');
      _searched = '';
      _filter = HistoryFilter.none;
      _refilter();
    });
  }

  WorkoutSession? _sessionAt(int index) {
    final page = index ~/ _pageSize;
    final sessions = _pages[page] ??= _readPage(page);
    final at = index - page * _pageSize;
    return at < sessions.length ? sessions[at] : null;
  }

  static List<int> _idsOfPage(int page, List<int> ids) =>
      ids.skip(page * _pageSize).take(_pageSize).toList();

  List<WorkoutSession?> _readPage(int page) {
    final repo = _repo;
    if (repo == null) return const [];
    final ids = _idsOfPage(page, _ids);
    try {
      final sessions = repo.sessions.getByIdsSync(ids);
      final missing = <int>{
        for (final session in sessions)
          if (session != null)
            for (final set in session.sets)
              if (!_names.containsKey(set.exerciseId)) set.exerciseId,
      };
      if (missing.isNotEmpty) {
        _names.addAll(repo.exercises.getTitlesSync(missing));
        for (final id in missing) {
          _names[id] ??= unknownExerciseName;
        }
      }
      return sessions;
    } on Object catch (error, stackTrace) {
      _unreadPages.add(page);
      // Read while the list builds: said right after, with a Retry.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _onLoadError(error, stackTrace),
      );
      return List.filled(ids.length, null);
    }
  }

  String? _gymNameOf(WorkoutSession session) =>
      session.gymId == null ? null : _gymNames[session.gymId];

  // Layout: rows have known heights, so a calendar jump knows where a day's
  // workout sits without building the rows above it.

  _Metrics _metrics(BuildContext context) => _Metrics.of(
    context,
    divider: _dividerLabel(_blockStart, dateFormatOf(context)),
  );

  double _extentAt(int index, _Metrics metrics, [WorkoutDateIndex? dates]) =>
      metrics.row +
      ((dates ?? _index).startsMonth(index) ? metrics.heading : 0);

  /// Whether the block divider stands in the list: a block is in force and
  /// workouts precede it.
  bool get _hasDivider => _blockStart != null && _earlierCount > 0;

  /// Rows in the list sliver: the workouts, plus the divider and (until
  /// tapped) the "show earlier" row.
  int get _displayCount {
    if (!_hasDivider) return _ids.length;
    return _showEarlier ? _ids.length + 1 : _ids.length + 2;
  }

  /// The workout [_sessionIndexAtDisplay] points at, -1 for the block
  /// divider and -2 for the show-earlier row.
  int _sessionIndexAtDisplay(int display) {
    if (!_hasDivider) return display;
    if (display < _blockCount) return display;
    if (display == _blockCount) return -1;
    if (!_showEarlier) return -2;
    return display - 1;
  }

  /// The display row a workout index sits on (for a calendar jump).
  int _displayIndexOfSession(int sessionIndex) {
    if (!_hasDivider || sessionIndex < _blockCount) return sessionIndex;
    return sessionIndex + 1;
  }

  double _extentAtDisplay(int display, _Metrics metrics) {
    final session = _sessionIndexAtDisplay(display);
    if (session == -1) return metrics.divider;
    if (session == -2) return metrics.showRow;
    if (session < 0 || session >= _ids.length) return metrics.row;
    return _extentAt(session, metrics);
  }

  void _revealEarlier() {
    _wantsEarlier = true;
    _reload();
    // The error shows over the list, and this row stands at its end.
    if (_error != null && _scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _openCalendar() async {
    final day = await showHistoryCalendar(context, index: _index);
    if (day == null || !mounted) return;
    final target = _index.firstIndexOn(day);
    if (target == null) return;
    final metrics = _metrics(context);
    final displayTarget = _displayIndexOfSession(target);
    var offset = 0.0;
    var length = 0.0;
    for (var i = 0; i < _displayCount; i++) {
      if (i == displayTarget) offset = length;
      length += _extentAtDisplay(i, metrics);
    }
    // The list scrolls under the pinned app bar, right after the restore
    // strip: only the strip scrolls away before it.
    final before = _restoreKey.currentContext?.size?.height ?? 0;
    var destination = math.max(0.0, before + offset);
    // A day near the end cannot reach the top: stop where the list ends,
    // worked out from the rows, since the list only estimates its length
    // until its end is built and a glide past the real end bounces back.
    final list = _listKey.currentContext?.findRenderObject();
    if (list is RenderSliver && _scroll.hasClients) {
      final end =
          list.constraints.precedingScrollExtent +
          length +
          _listBottom -
          _scroll.position.viewportDimension;
      destination = math.max(0.0, math.min(destination, end));
    }
    _unmark?.cancel();
    if (Motion.reduced(context) || !_scroll.hasClients) {
      setState(() => _marked = target);
      _markFor(target, Duration.zero);
      _scroll.jumpTo(destination);
      return;
    }
    setState(() => _marked = null);
    final glide = _glideTo(destination);
    // The mark tints in over the glide's last stretch, in as it lands.
    final tintLead = Motion.state * 0.6;
    _markFor(target, glide > tintLead ? glide - tintLead : Duration.zero);
  }

  /// Marks the row [target] after [delay], for a moment.
  void _markFor(int target, Duration delay) {
    void unmarkLater() => _unmark = Timer(_markHold, () {
      if (mounted) setState(() => _marked = null);
    });
    if (delay == Duration.zero) {
      unmarkLater();
      return;
    }
    _unmark = Timer(delay, () {
      if (!mounted) return;
      setState(() => _marked = target);
      unmarkLater();
    });
  }

  /// Glides the list to [destination] as the calendar sheet leaves, and
  /// returns how long the glide takes. A day more than about a screen away
  /// is cut to first, to a screen and a bit short of it, mostly hidden by
  /// the leaving sheet: months of rows smearing past could not be read.
  /// The cut also builds the rows around the day, so the list's length,
  /// only estimated until its end is built, no longer stops the glide
  /// short of it.
  Duration _glideTo(double destination) {
    final position = _scroll.position;
    final lead = position.viewportDimension * 1.15;
    final distance = destination - position.pixels;
    if (distance.abs() > lead) {
      _scroll.jumpTo(destination - distance.sign * lead);
    }
    final glide = (destination - position.pixels).abs();
    final duration = Duration(
      milliseconds: (260 + glide * 0.35).clamp(320, 480).round(),
    );
    unawaited(
      _scroll
          .animateTo(destination, duration: duration, curve: Motion.enter)
          .then((_) {
            // Near the list's end the estimate can still stop the glide
            // early: finish the last pixels, unless a finger took the list.
            if (!_scroll.hasClients) return;
            final now = _scroll.position;
            if (now.pixels < destination - 0.5 &&
                now.pixels >= now.maxScrollExtent - 1) {
              _scroll.jumpTo(destination);
            }
          }),
    );
    return duration;
  }

  /// How long a calendar jump's row stays marked.
  static const _markHold = Duration(milliseconds: 1600);

  final _restoreKey = GlobalKey(debugLabel: 'history restore strip');
  final _listKey = GlobalKey(debugLabel: 'history list');

  /// The room under the list's last row.
  static const double _listBottom = 32;

  @override
  Widget build(BuildContext context) {
    final metrics = _metrics(context);
    // Opening or closing search fades the other page in, on a state
    // change's clock, instead of cutting to it. (The two share one scroll
    // controller, so they never show together.)
    return TweenAnimationBuilder<double>(
      key: ValueKey<bool>(_searching),
      tween: Tween<double>(begin: 0, end: 1),
      duration: Motion.of(context, Motion.state),
      curve: Motion.enter,
      builder: (context, shown, child) => Opacity(opacity: shown, child: child),
      child: _searching
          ? _buildSearch(context, metrics)
          : _buildList(context, metrics),
    );
  }

  Widget _buildList(BuildContext context, _Metrics metrics) {
    final hasWorkouts = !_index.isEmpty;
    final nothing = !hasWorkouts && !_hasDivider;
    return CustomScrollView(
      controller: _scroll,
      slivers: <Widget>[
        CustomAppBar(
          context,
          title: 'History',
          actions: [
            if (hasWorkouts) ...[
              .icon(
                FLucideIcons.search,
                tooltip: 'Search',
                onPress: _openSearch,
              ),
              .icon(
                FLucideIcons.calendarDays,
                tooltip: 'Calendar',
                onPress: _openCalendar,
              ),
            ],
          ],
        ),
        SliverToBoxAdapter(
          child: MaxWidth(
            key: _restoreKey,
            child: Column(
              children: <Widget>[
                const _RestoreSlot(),
                if (_error != null) _loadError(stale: !nothing),
              ],
            ),
          ),
        ),
        if (nothing && _error == null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _blockStart != null
                ? _HistoryMessage(
                    icon: FLucideIcons.history,
                    title: 'No workouts in this block yet',
                    message:
                        'This block started '
                        '${shortDateLabel(_blockStart!, dateFormatOf(context))}. '
                        'Finish a workout in the Workout tab and it shows '
                        'up here.',
                  )
                : const _HistoryMessage(
                    icon: FLucideIcons.history,
                    title: 'No workouts logged yet',
                    message:
                        'Finish a workout in the Workout tab and it shows up '
                        'here, with every set you logged.',
                  ),
          )
        else if (!nothing) ...[
          // An empty block with earlier workouts still offers the divider
          // and its reveal row under this note.
          if (_index.isEmpty && _blockStart != null && _error == null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: MaxWidth(
                  child: Text(
                    'No workouts in this block yet. This block started '
                    '${shortDateLabel(_blockStart!, dateFormatOf(context))}.',
                    style: context.theme.typography.body.sm.copyWith(
                      color: context.theme.colors.mutedForeground,
                    ),
                  ),
                ),
              ),
            ),
          SliverPadding(
            key: _listKey,
            padding: const EdgeInsets.only(bottom: _listBottom),
            sliver: SteppedRows(
              run: null,
              steps: _firstSteps,
              count: _displayCount,
              builder: (context, count) => SliverVariedExtentList.builder(
                itemCount: count,
                itemExtentBuilder: (index, _) =>
                    index < count ? _extentAtDisplay(index, metrics) : null,
                itemBuilder: (context, index) =>
                    _displayRow(context, index, metrics),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _loadError({required bool stale}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: LoadError(
      what: 'your history',
      stale: stale,
      note: stale ? null : 'Your workouts are still saved.',
      onRetry: _reload,
    ),
  );

  Widget _buildSearch(BuildContext context, _Metrics metrics) {
    final unread = identical(_search, HistorySearchData.empty);
    final failed = _searchError != null || _error != null;
    final searched = !_query.isEmpty || !_filter.isEmpty;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSearch();
      },
      child: CustomScrollView(
        controller: _scroll,
        slivers: <Widget>[
          _kept.part(
            'search bar',
            [_filter.activeCount, unread],
            () => _SearchBar(
              controller: _queryText,
              filters: _filter.activeCount,
              onChanged: _onQueryChanged,
              onClose: _closeSearch,
              onFilters: unread ? null : () => _openFilters(),
            ),
          ),
          if (failed)
            SliverToBoxAdapter(
              child: MaxWidth(child: _loadError(stale: !unread)),
            ),
          // Grows in with the first search instead of pushing the results
          // down in one frame, and shrinks away when it is cleared.
          SliverToBoxAdapter(
            child: AnimatedReveal(
              child: !(searched && _results.isNotEmpty)
                  ? null
                  : MaxWidth(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: _FilterSentence(
                          pieces: filterSummary(
                            _filter,
                            _search,
                            dateFormatOf(context),
                            count: _results.length,
                            matching: _query.isEmpty
                                ? null
                                : _readsAs ?? _queryText.text.trim(),
                          ),
                          boxed: !_filter.isEmpty,
                          onPart: (part) => _openFilters(focus: part),
                          onClear: _filter.isEmpty
                              ? null
                              : () => _setFilter(HistoryFilter.none),
                        ),
                      ),
                    ),
            ),
          ),
          if (_results.isEmpty && !unread)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _HistoryMessage(
                icon: FLucideIcons.searchX,
                title: 'No workouts match',
                message: _filter.isEmpty
                    ? 'Try another name: a split, a day, an exercise or a gym.'
                    : 'Try fewer filters, or another search.',
                action: (
                  label: _filter.isEmpty
                      ? 'Clear search'
                      : 'Clear search and filters',
                  onPress: _clearSearch,
                ),
              ),
            )
          else if (!unread) ...[
            SliverPadding(
              padding: EdgeInsets.only(top: searched ? 0 : 4, bottom: 32),
              sliver: SteppedRows(
                run: _run,
                steps: _steps,
                count: _results.length,
                builder: (context, count) => SliverVariedExtentList.builder(
                  itemCount: count,
                  itemExtentBuilder: (index, _) => index < count
                      ? _extentAt(index, metrics, _resultDates)
                      : null,
                  itemBuilder: (context, index) => _row(
                    context,
                    index,
                    metrics,
                    dates: _resultDates,
                    session: _search.sessions[_results[index].id],
                    names: _search.exerciseNames,
                    query: _query,
                  ),
                ),
              ),
            ),
            const KeyboardRoom(),
          ],
        ],
      ),
    );
  }

  /// Display row [display] of the list: a workout, the block divider, or
  /// the row that reveals the workouts before the block.
  Widget _displayRow(BuildContext context, int display, _Metrics metrics) {
    final session = _sessionIndexAtDisplay(display);
    if (session == -1) {
      return MaxWidth(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            height: metrics.divider,
            child: _BlockDivider(
              label: _dividerLabel(_blockStart, dateFormatOf(context)),
            ),
          ),
        ),
      );
    }
    if (session == -2) {
      final theme = context.theme;
      final label = _earlierCount == 1
          ? 'Show 1 earlier workout'
          : 'Show $_earlierCount earlier workouts';
      return MaxWidth(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Semantics(
            button: true,
            label: label,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _revealEarlier,
              child: AnimatedContainer(
                duration: Motion.of(context, Motion.state),
                curve: Motion.enter,
                height: metrics.showRow,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: theme.colors.border),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    AppIcon(
                      FLucideIcons.chevronDown,
                      size: 18,
                      color: theme.colors.mutedForeground,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.sm.copyWith(
                          color: theme.colors.foreground,
                          fontWeight: FontWeight.w600,
                          height: _rowLine,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return _row(context, session, metrics);
  }

  /// Row [index] of the list: of the whole history, or of [dates], the
  /// dates of what search shows, with its [session].
  Widget _row(
    BuildContext context,
    int index,
    _Metrics metrics, {
    WorkoutDateIndex? dates,
    WorkoutSession? session,
    Map<int, String>? names,
    FuzzyQuery? query,
  }) {
    final list = dates ?? _index;
    final shown = dates == null ? _sessionAt(index) : session;
    final start = list.startAt(index);
    final heading = list.startsMonth(index)
        ? (
            label: monthLabel(start.year, start.month),
            count: list.countInMonth(start.year, start.month),
          )
        : null;
    if (shown == null) return _placed(heading, metrics, null);
    final (:exercises, :found) = _exercisesOf(shown, names ?? _names, query);
    final marked = dates == null && _marked == index;
    // By its workout, not its place: a letter typed moves most rows.
    return _kept.part(
      ('row', shown.id),
      [
        identityHashCode(shown),
        heading,
        metrics.row,
        metrics.heading,
        marked,
        exercises.join('\n'),
        found.join('\n'),
      ],
      () => _placed(
        heading,
        metrics,
        _SessionRow(
          session: shown,
          exercises: exercises,
          found: found,
          height: metrics.row,
          marked: marked,
          // The page's own: the row is kept over the list it was built in.
          onOpen: () => pushTo(
            this.context,
            SessionDetailPage(session: shown, gymName: _gymNameOf(shown)),
          ),
        ),
      ),
    );
  }

  /// [row] under the [heading] of its month, if it starts one; the room of a
  /// workout that could not be read without one.
  static Widget _placed(
    ({String label, int count})? heading,
    _Metrics metrics,
    Widget? row,
  ) => RowTextScale(
    child: MaxWidth(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (heading != null)
              _MonthHeading(
                label: heading.label,
                count: heading.count,
                height: metrics.heading,
              ),
            row ?? SizedBox(height: metrics.row),
          ],
        ),
      ),
    ),
  );

  /// The names of the exercises of [session], the ones [query] finds first.
  static ({List<String> exercises, Set<String> found}) _exercisesOf(
    WorkoutSession session,
    Map<int, String> names,
    FuzzyQuery? query,
  ) {
    final exercises = [
      for (final group in groupByExercise(session.sets))
        names[group.exerciseId] ?? unknownExerciseName,
    ];
    final found = query == null || query.isEmpty
        ? const <String>{}
        : {
            for (final name in exercises)
              if (query.findsAny(searchWords(name))) name,
          };
    if (found.isNotEmpty) {
      exercises.sort(
        (a, b) => (found.contains(a) ? 0 : 1) - (found.contains(b) ? 0 : 1),
      );
    }
    return (exercises: exercises, found: found);
  }
}

/// The block divider's words: when the block in view started.
String _dividerLabel(DateTime? started, DateTimeFormat format) =>
    started == null
    ? 'Training block'
    : 'Training block started ${shortDateLabel(started, format)}';

/// The style of the block divider's label.
TextStyle _dividerStyle(FThemeData theme) => theme.typography.body.xs.copyWith(
  color: theme.colors.mutedForeground,
  fontWeight: FontWeight.w600,
  height: _rowLine,
);

/// The least room the divider's rule keeps beside its label, gap included.
const double _dividerRule = 12 + 24;

/// Where this block starts: its label on the left, in line with the month
/// headings, and a rule running from it to the edge, as a line drawn under
/// what came before. The label always shows whole: it takes the width it
/// needs first, the rule gets the rest, and on a narrow screen with large
/// text it wraps rather than cut off ([_Metrics.divider] makes room).
class _BlockDivider extends StatelessWidget {
  const _BlockDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: <Widget>[
          const SizedBox(width: 2),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.max(0, constraints.maxWidth - 2 - _dividerRule),
            ),
            child: Text(label, style: _dividerStyle(theme)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 1,
              child: ColoredBox(color: theme.colors.border),
            ),
          ),
        ],
      ),
    );
  }
}

/// Row and heading heights, from the text they hold at the current text
/// size, so every row of the list has a height known before it is built.
class _Metrics {
  const _Metrics({
    required this.row,
    required this.heading,
    required this.divider,
    required this.showRow,
  });

  /// [divider] is the block divider's label: the divider grows a line for
  /// every line its label wraps to at this screen's width.
  factory _Metrics.of(BuildContext context, {required String divider}) {
    final theme = context.theme;
    final type = theme.typography.body;
    final scaler = rowTextScalerOf(context);
    final listWidth =
        math.min(MediaQuery.sizeOf(context).width, MaxWidth.defaultMaxWidth) -
        32;
    final dividerText = TextPainter(
      text: TextSpan(
        text: divider,
        style: drawnTextStyle(context, _dividerStyle(theme)),
      ),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: math.max(1, listWidth - 2 - _dividerRule));
    final dividerHeight = dividerText.height;
    dividerText.dispose();
    double line(TextStyle style, double height) =>
        scaler.scale(style.fontSize ?? 14) * height;
    // With little room the length and the sets get a line of their own, and
    // the name a second one, see [_SessionRow].
    final under = isTightOf(context)
        ? 2 + line(type.xs, _rowLine) + line(type.sm, _rowLine)
        : 0;
    final middle =
        line(type.sm, _rowLine) + 2 + line(type.xs, _rowLine) + under;
    final gutter = line(type.xs2, _rowLine) + line(type.md, _dayLine);
    return _Metrics(
      row: (math.max(math.max(middle, gutter), 40) + 2 * _rowPadding + 1)
          .ceilToDouble(),
      heading: (line(type.xs, _rowLine) + 26).ceilToDouble(),
      divider: (dividerHeight + 28).ceilToDouble(),
      showRow: math.max(
        (line(type.sm, _rowLine) + 2 * _rowPadding + 1).ceilToDouble(),
        44,
      ),
    );
  }

  final double row;
  final double heading;

  /// The block divider between this block and everything before it.
  final double divider;

  /// The "show earlier workouts" row under the divider.
  final double showRow;
}

const double _rowPadding = 10;
const double _rowLine = 1.3;
const double _dayLine = 1.15;

class _MonthHeading extends StatelessWidget {
  const _MonthHeading({
    required this.label,
    required this.count,
    required this.height,
  });

  final String label;
  final int count;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.xs.copyWith(
                  fontWeight: FontWeight.w600,
                  height: _rowLine,
                ),
              ),
            ),
            Text(
              plural('workout', count),
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
                height: _rowLine,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One finished workout: the day on the left, what was done in the middle,
/// how long it took and its working sets on the right. With little room
/// ([isTightOf]) those two go under the exercises, so the name keeps the
/// width.
class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.session,
    required this.exercises,
    required this.found,
    required this.height,
    required this.marked,
    required this.onOpen,
  });

  final WorkoutSession session;
  final List<String> exercises;

  /// The exercises the search shown finds, in bold.
  final Set<String> found;
  final double height;

  /// Just jumped to from the calendar.
  final bool marked;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final type = theme.typography.body;
    final muted = theme.colors.mutedForeground;
    final start = session.startTime;
    final end = session.endTime;
    const tabular = [FontFeature.tabularFigures()];
    final tight = isTightOf(context);
    final length = sessionLength(start, end);
    final sets = plural('set', workingSetCount(session.sets));
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        // The jump's mark tints in and out like any state change.
        child: AnimatedContainer(
          duration: Motion.of(context, Motion.state),
          curve: Motion.enter,
          height: height,
          padding: const EdgeInsets.symmetric(
            horizontal: 2,
            vertical: _rowPadding,
          ),
          decoration: BoxDecoration(
            color: marked ? theme.colors.muted : theme.colors.background,
            border: Border(bottom: BorderSide(color: theme.colors.border)),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                // As wide as "Wed" and "29" at this text size.
                width: math.max(36, MediaQuery.textScalerOf(context).scale(30)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      weekdayLabel(start),
                      maxLines: 1,
                      style: type.xs2.copyWith(color: muted, height: _rowLine),
                    ),
                    Text(
                      '${start.day}',
                      maxLines: 1,
                      style: type.md.copyWith(
                        fontWeight: FontWeight.w700,
                        height: _dayLine,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    NameWithRecords(
                      name: session.title,
                      sessionId: session.id,
                      maxLines: tight ? 2 : 1,
                      style: type.sm.copyWith(
                        fontWeight: FontWeight.w600,
                        height: _rowLine,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      _previewSpan(exercises, found, theme.colors.foreground),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.xs.copyWith(color: muted, height: _rowLine),
                    ),
                    if (tight) ...[
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            if (length != null)
                              TextSpan(
                                text: '${lengthLabel(length)}, ',
                                style: TextStyle(
                                  color: theme.colors.foreground,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            TextSpan(text: sets),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.xs.copyWith(
                          color: muted,
                          height: _rowLine,
                          fontFeatures: tabular,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!tight) ...[
                const SizedBox(width: 12),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    if (length != null)
                      Text(
                        lengthLabel(length),
                        maxLines: 1,
                        style: type.xs.copyWith(
                          fontWeight: FontWeight.w600,
                          height: _rowLine,
                          fontFeatures: tabular,
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      sets,
                      maxLines: 1,
                      style: type.xs.copyWith(
                        color: muted,
                        height: _rowLine,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The last discarded workout, while it can still be brought back and no
/// other workout is running.
class _RestoreSlot extends StatefulWidget {
  const _RestoreSlot();

  @override
  State<_RestoreSlot> createState() => _RestoreSlotState();
}

class _RestoreSlotState extends State<_RestoreSlot> {
  /// Rebuilds when the restore window closes: no state change marks it.
  Timer? _expiry;

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  void _scheduleExpiry(WorkoutState state) {
    _expiry?.cancel();
    final at = state.discardedAt;
    if (at == null) return;
    final left = at
        .add(WorkoutState.discardRestoreWindow)
        .difference(DateTime.now());
    if (left.isNegative) return;
    _expiry = Timer(left + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final WorkoutCubit cubit;
    try {
      cubit = context.read<WorkoutCubit>();
    } on ProviderNotFoundException {
      return const SizedBox.shrink();
    }
    return BlocBuilder<WorkoutCubit, WorkoutState>(
      bloc: cubit,
      buildWhen: (a, b) =>
          a.isInProgress != b.isInProgress ||
          a.discardedSnapshot != b.discardedSnapshot ||
          a.discardedAt != b.discardedAt,
      builder: (context, state) {
        final restorable = state.canRestoreDiscarded();
        if (restorable) {
          _scheduleExpiry(state);
        } else {
          _expiry?.cancel();
        }
        final snapshot = state.discardedSnapshot;
        return AnimatedReveal(
          child: restorable && snapshot != null
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                  child: RestoreStrip(
                    title: snapshot.name,
                    discardedAt: state.discardedAt!,
                    sets: loggedCountsLabel(snapshot.sets),
                    onRestore: () {
                      cubit.restoreDiscardedWorkout(
                        defaultRest:
                            context
                                .read<SettingsCubit?>()
                                ?.state
                                .defaultRestSeconds ??
                            initialDefaultRestSeconds,
                      );
                      HomePageSingleton().changeTab(TabName.currentWorkout);
                    },
                  ),
                )
              : null,
        );
      },
    );
  }
}

/// Where the page says what is (not) there and what to do about it.
class _HistoryMessage extends StatelessWidget {
  const _HistoryMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final ({String label, VoidCallback onPress})? action;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          AppIcon(icon, size: 36, color: theme.colors.mutedForeground),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.typography.body.sm.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: theme.typography.body.xs.copyWith(
                color: theme.colors.mutedForeground,
                height: 1.4,
              ),
            ),
          ),
          if (action case final action?) ...[
            const SizedBox(height: 16),
            AppButton.secondary(
              wide: false,
              label: action.label,
              onPress: action.onPress,
            ),
          ],
        ],
      ),
    );
  }
}

/// [exercisePreview] with the [found] names in bold [ink].
TextSpan _previewSpan(List<String> names, Set<String> found, Color ink) {
  if (found.isEmpty) return TextSpan(text: exercisePreview(names));
  const shown = 2;
  final listed = names.length <= shown ? names : names.take(shown).toList();
  return TextSpan(
    children: <InlineSpan>[
      for (final (i, name) in listed.indexed) ...[
        if (i > 0) const TextSpan(text: ', '),
        TextSpan(
          text: name,
          style: found.contains(name)
              ? TextStyle(color: ink, fontWeight: FontWeight.w600)
              : null,
        ),
      ],
      if (names.length > shown)
        TextSpan(text: ' and ${names.length - shown} more'),
    ],
  );
}

/// Search's header, pinned: back out of search, the field, and the filter
/// button, filled in ink with the count of parts set while any is.
class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.filters,
    required this.onChanged,
    required this.onClose,
    required this.onFilters,
  });

  final TextEditingController controller;
  final int filters;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;
  final VoidCallback? onFilters;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    return PinnedHeaderSliver(
      child: ColoredBox(
        color: colors.background,
        child: Padding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: MaxWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: FTextField(
                      control: FTextFieldControl.managed(
                        controller: controller,
                        onChange: (value) => onChanged(value.text),
                      ),
                      autofocus: true,
                      hint: 'Search workouts',
                      textInputAction: TextInputAction.search,
                      prefixBuilder: (context, style, variants) =>
                          FTextField.prefixIconBuilder(
                            context,
                            style,
                            variants,
                            const AppIcon(FLucideIcons.search),
                          ),
                      clearable: (value) => value.text.isNotEmpty,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _FilterButton(count: filters, onPress: onFilters),
                  AppButton.quiet(label: 'Cancel', onPress: onClose),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.count, required this.onPress});

  final int count;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final active = count > 0;
    return FTooltip(
      tipBuilder: (_, _) => const Text('Filters'),
      child: FTappable(
        semanticsLabel: active
            ? 'Filters, ${count == 1 ? '1 set' : '$count set'}'
            : 'Filters',
        onPress: onPress,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: active ? colors.foreground : colors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: active ? colors.foreground : colors.border,
                    ),
                  ),
                  child: AppIcon(
                    FLucideIcons.slidersHorizontal,
                    size: 18,
                    color: active ? colors.background : colors.foreground,
                  ),
                ),
              ),
              if (active)
                Positioned(
                  top: -6,
                  right: -6,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.background,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: colors.foreground, width: 1.5),
                    ),
                    child: Text(
                      '$count',
                      style: context.theme.typography.body.xs.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        color: colors.foreground,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What search shows, read back as a sentence: "9 workouts from Push Pull
/// Legs, on Push days." Each filter part in it is underlined and opens the
/// filter sheet at that part; a tap beside them takes the nearest. [boxed] outlines it while filters are set,
/// with Clear to drop them.
class _FilterSentence extends StatefulWidget {
  const _FilterSentence({
    required this.pieces,
    required this.boxed,
    required this.onPart,
    required this.onClear,
  });

  final List<SummaryPiece> pieces;
  final bool boxed;
  final ValueChanged<FilterPart> onPart;
  final VoidCallback? onClear;

  @override
  State<_FilterSentence> createState() => _FilterSentenceState();
}

class _FilterSentenceState extends State<_FilterSentence> {
  final List<TapGestureRecognizer> _taps = [];
  final _textKey = GlobalKey();

  void _dropTaps() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  TapGestureRecognizer _tap(VoidCallback onTap) {
    final tap = TapGestureRecognizer()..onTap = onTap;
    _taps.add(tap);
    return tap;
  }

  /// Opens the part nearest to a tap that landed beside the words.
  void _tapNearest(TapUpDetails details) {
    final paragraph = _textKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return;
    final tap = paragraph.globalToLocal(details.globalPosition);
    FilterPart? nearest;
    var best = double.infinity;
    var start = 0;
    for (final piece in widget.pieces) {
      final end = start + piece.text.length;
      if (piece.part case final part?) {
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
        );
        for (final box in boxes) {
          final rect = box.toRect();
          final dx = tap.dx - tap.dx.clamp(rect.left, rect.right);
          final dy = tap.dy - tap.dy.clamp(rect.top, rect.bottom);
          final distance = dx * dx + dy * dy;
          if (distance < best) {
            best = distance;
            nearest = part;
          }
        }
      }
      start = end;
    }
    if (nearest != null) widget.onPart(nearest);
  }

  @override
  void dispose() {
    _dropTaps();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    _dropTaps();
    final spans = <InlineSpan>[
      for (final (i, piece) in widget.pieces.indexed)
        if (i == 0)
          TextSpan(
            text: piece.text,
            style: TextStyle(
              color: colors.foreground,
              fontWeight: FontWeight.w600,
            ),
          )
        else if (piece.part case final part?)
          TextSpan(
            text: piece.text,
            recognizer: _tap(() => widget.onPart(part)),
            style: TextStyle(
              color: colors.foreground,
              fontWeight: FontWeight.w500,
              decoration: TextDecoration.underline,
              decorationColor: colors.border,
              decorationThickness: 1.5,
            ),
          )
        else
          TextSpan(text: piece.text),
    ];
    final text = Text.rich(
      key: _textKey,
      TextSpan(children: spans),
      style: theme.typography.body.xs.copyWith(
        color: colors.mutedForeground,
        // Lines with parts to tap are 28 px apart.
        height: widget.boxed ? 2 : 1.5,
      ),
    );
    if (!widget.boxed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(2, 2, 2, 6),
        child: SizedBox(width: double.infinity, child: text),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            // The words have their own taps, for screen readers too.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapUp: _tapNearest,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
                child: text,
              ),
            ),
          ),
          if (widget.onClear case final onClear?)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 2, 4, 2),
              child: AppButton.quiet(
                small: true,
                label: 'Clear',
                onPress: onClear,
              ),
            ),
        ],
      ),
    );
  }
}
