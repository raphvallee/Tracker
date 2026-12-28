import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:tracker/domain/models/app_theme.dart';
import 'package:tracker/domain/models/date_time_format.dart';
import 'package:tracker/domain/models/effort_scale.dart';
import 'package:tracker/domain/models/graph_config.dart';
import 'package:tracker/domain/models/number_entry.dart';
import 'package:tracker/domain/models/rep_mode.dart';
import 'package:tracker/domain/models/rest_clock.dart';
import 'package:tracker/domain/models/training_block.dart';
import 'package:tracker/domain/models/weight_unit.dart';
import 'package:tracker/ui/settings/view_models/settings_cubit.dart';

import '../../../testing/fakes/in_memory_storage.dart';

void main() {
  test('values the app never writes read as ones it does', () {
    final state = SettingsState.fromJson({
      'v': '13',
      'unit': 'pounds',
      'graphs': [
        {'exerciseId': 7.9},
        {'exerciseId': -3},
      ],
    });
    expect(state.unit, WeightUnit.pounds);
    expect(state.graphs, isEmpty);
    final newer = SettingsState.fromJson({
      'v': 13,
      'defaultRestSeconds': 137,
      'trainingBlocks': [
        {'start': '2026-01-01T00:00:00Z', 'carryOverPercent': 150},
        {'start': '2026-01-01T00:00:00Z', 'name': 'Again'},
      ],
    });
    expect(newer.defaultRestSeconds, 135);
    expect(newer.trainingBlocks.single.name, 'Again');
    expect(newer.trainingBlocks.single.carryOverPercent, isNull);
  });

  group('Setting conversions & state', () {
    test('converts pounds and kilograms at the UI boundary', () {
      expect(WeightUnit.kilograms.fromKilograms(100), 100);
      expect(WeightUnit.pounds.fromKilograms(100), closeTo(220.462, 0.001));
      expect(WeightUnit.pounds.toKilograms(220.46226218), closeTo(100, 0.001));
    });

    test('malformed settings values use safe defaults', () {
      final state = SettingsState.fromJson({
        'unit': Object(),
        'defaultReps': 'bad',
        'defaultRepRangeMin': Object(),
        'defaultRepRangeMax': 0,
        'graphs': [
          null,
          'bad',
          {'title': ''},
        ],
      });
      expect(state, SettingsState());
      expect(
        () => state.graphs.add(const GraphConfig(exerciseId: 1)),
        throwsUnsupportedError,
      );
    });

    test('malformed rep range falls back to the default range', () {
      final crossed = SettingsState.fromJson({
        'defaultRepRangeMin': 15,
        'defaultRepRangeMax': 10,
      });
      expect(
        crossed.defaultRepRangeMin,
        SettingsState.initialDefaultRepRangeMin,
      );
      expect(
        crossed.defaultRepRangeMax,
        SettingsState.initialDefaultRepRangeMax,
      );

      final negative = SettingsState.fromJson({
        'defaultReps': -2,
        'defaultRepRangeMin': -1,
        'defaultRepRangeMax': 12,
      });
      expect(negative.defaultReps, SettingsState.initialDefaultReps);
      expect(
        negative.defaultRepRangeMin,
        SettingsState.initialDefaultRepRangeMin,
      );
    });

    test('persists graphs and their range, ignoring malformed entries', () {
      const graph = GraphConfig(exerciseId: 7, metric: GraphMetric.record1rm);
      final state = SettingsState(
        graphs: [graph],
        graphRange: GraphTimeframe.lastYear,
      );
      final restored = SettingsState.fromJson({
        ...state.toJson(),
        'graphs': [
          ...state.toJson()['graphs'] as List<dynamic>,
          {'metric': 'volume'},
        ],
      });
      expect(restored.graphs, [graph]);
      expect(restored.graphRange, GraphTimeframe.lastYear);
    });

    test('v2 graphs keep their exercise; "All exercises" ones are dropped', () {
      final restored = SettingsState.fromJson({
        'v': 2,
        'graphs': [
          {
            'title': 'Bench progress',
            'exerciseId': 7,
            'metric': 'peakWeight',
            'timeframe': 'last30Days',
          },
          {'title': 'Everything', 'exerciseId': null, 'metric': 'volume'},
        ],
      });
      expect(restored.graphs, [
        const GraphConfig(exerciseId: 7, metric: GraphMetric.peakWeight),
      ]);
      expect(restored.graphRange, GraphTimeframe.last3Months);
    });
  });

  group('SettingsState schema versioning', () {
    test('legacy payloads without a version read as v1', () {
      final state = SettingsState.fromJson({
        'unit': 'pounds',
        'showHeavyWeightWarning': false,
      });
      expect(state.unit, WeightUnit.pounds);
      expect(state.showHeavyWeightWarning, isFalse);
    });

    test('versioned payload round-trips with the v field', () {
      final state = SettingsState(
        unit: WeightUnit.pounds,
        prefillSets: false,
        numberEntry: NumberEntry.phoneKeyboard,
        effortScale: EffortScale.rir,
        currentSplitId: 4,
        splitsUsedAt: {3: DateTime(2026, 11, 8, 9)},
        defaultRepMode: RepMode.fixed,
        defaultReps: 5,
        defaultRepRangeMin: 6,
        defaultRepRangeMax: 9,
        showHeavyWeightWarning: false,
        heavyWeightConfirmed: true,
        graphs: const [
          GraphConfig(exerciseId: 7, metric: GraphMetric.record1rm),
        ],
        graphRange: GraphTimeframe.lastYear,
        graphScope: GraphScope.overall,
        effectiveReps: true,
        restClock: RestClock.timer,
        oneTapExercise: true,
        defaultRestSeconds: 90,
        trainingBlocks: [
          TrainingBlock(
            start: DateTime(2026, 11, 3),
            name: 'Comeback',
            carryOverPercent: 80,
          ),
        ],
        blockPromptDismissedAt: DateTime(2026, 12, 1, 10),
        theme: AppTheme.dark,
        timeFormat: TimeFormat.twelveHour,
        dateOrder: DateOrder.monthFirst,
      );
      final json = state.toJson();
      expect(json['v'], 13);
      // A backup restored in another time zone must mean the same instants.
      expect(json['blockPromptDismissedAt'], endsWith('Z'));
      expect((json['splitsUsedAt'] as Map)['3'], endsWith('Z'));
      expect(
        ((json['trainingBlocks'] as List).single as Map)['start'],
        endsWith('Z'),
      );
      final restored = SettingsState.fromJson(json);
      expect(restored, state);
    });

    test('v1 payloads read the new logging settings as defaults', () {
      final state = SettingsState.fromJson({
        'v': 1,
        'unit': 'pounds',
        'numberEntry': 'steppers',
      });
      expect(state.unit, WeightUnit.pounds);
      expect(state.prefillSets, isTrue);
      expect(state.numberEntry, NumberEntry.keypadSteppers);
      expect(state.currentSplitId, isNull);
    });

    test('the removed plain keypad and steppers read as the default', () {
      for (final name in ['keypad', 'steppers']) {
        expect(
          SettingsState.fromJson({'v': 3, 'numberEntry': name}).numberEntry,
          NumberEntry.keypadSteppers,
        );
      }
    });

    test('malformed v2 logging settings use safe defaults', () {
      final state = SettingsState.fromJson({
        'v': 2,
        'prefillSets': 'yes',
        'numberEntry': 'abacus',
        'currentSplitId': 'one',
      });
      expect(state.prefillSets, isTrue);
      expect(state.numberEntry, NumberEntry.keypadSteppers);
      expect(state.currentSplitId, isNull);
    });

    test('unknown schema version falls back to defaults', () {
      final state = SettingsState.fromJson({
        'v': 99,
        'unit': 'pounds',
        'showHeavyWeightWarning': false,
      });
      expect(state, SettingsState());
      expect(state.unit, WeightUnit.kilograms);
      expect(state.showHeavyWeightWarning, isTrue);
    });
  });

  test('a deleted exercise takes its graphs with it', () {
    HydratedBloc.storage = InMemoryStorage();
    final cubit = SettingsCubit()
      ..addGraph(const GraphConfig(exerciseId: 1))
      ..addGraph(const GraphConfig(exerciseId: 2))
      ..forgetExercise(1);
    expect(cubit.state.graphs.map((g) => g.exerciseId), [2]);
  });

  group('training blocks', () {
    setUp(() => HydratedBloc.storage = InMemoryStorage());

    test('a v6 payload reads with empty blocks and no dismissal', () {
      final restored = SettingsState.fromJson({'v': 6, 'unit': 'pounds'});
      expect(restored.trainingBlocks, isEmpty);
      expect(restored.blockPromptDismissedAt, isNull);
    });

    test(
      'a v7 payload round-trips blocks sorted by start, plus the dismissal',
      () {
        final state = SettingsState(
          trainingBlocks: [
            TrainingBlock(
              start: DateTime(2026, 11, 3),
              name: 'Comeback',
              carryOverPercent: 80,
            ),
            TrainingBlock(start: DateTime(2026, 1, 5)),
          ],
          blockPromptDismissedAt: DateTime(2026, 12, 1, 10),
        );
        final restored = SettingsState.fromJson(state.toJson());
        expect(restored.trainingBlocks.map((b) => b.start), [
          DateTime(2026, 1, 5),
          DateTime(2026, 11, 3),
        ]);
        expect(restored.trainingBlocks.last.name, 'Comeback');
        expect(restored.trainingBlocks.last.carryOverPercent, 80);
        expect(restored.blockPromptDismissedAt, DateTime(2026, 12, 1, 10));
      },
    );

    test('malformed block entries are skipped, not fatal', () {
      final restored = SettingsState.fromJson({
        'v': 7,
        'trainingBlocks': [
          {'start': '2026-11-03T09:00:00.000', 'name': 'Kept'},
          {'name': 'No start'},
          'junk',
          null,
        ],
        'blockPromptDismissedAt': 'soon',
      });
      expect(restored.trainingBlocks, [
        TrainingBlock(start: DateTime(2026, 11, 3, 9), name: 'Kept'),
      ]);
      expect(restored.blockPromptDismissedAt, isNull);
      expect(
        SettingsState.fromJson({'v': 7, 'trainingBlocks': 'junk'})
            .trainingBlocks,
        isEmpty,
      );
    });

    test('startTrainingBlock ignores a future start and one before the current block', () {
      final cubit = SettingsCubit(now: () => DateTime(2026, 12, 10, 9));
      addTearDown(cubit.close);

      cubit.startTrainingBlock(start: DateTime(2026, 12, 11));
      expect(cubit.state.trainingBlocks, isEmpty, reason: 'in the future');

      cubit.startTrainingBlock(start: DateTime(2026, 11, 3));
      final before = cubit.state;
      cubit.startTrainingBlock(start: DateTime(2026, 11, 2));
      expect(cubit.state, before, reason: 'before the current block');
    });

    test('restore carries the blocks from a backup payload', () {
      final cubit = SettingsCubit(now: () => DateTime(2026, 12, 10));
      addTearDown(cubit.close);
      final backupSettings = SettingsState(
        trainingBlocks: [
          TrainingBlock(
            start: DateTime(2026, 11, 3),
            name: 'Comeback',
            carryOverPercent: 80,
          ),
        ],
        blockPromptDismissedAt: DateTime(2026, 11, 20),
      ).toJson();

      cubit.restore(backupSettings);
      expect(cubit.state.trainingBlocks.single.name, 'Comeback');
      expect(cubit.state.blockPromptDismissedAt, DateTime(2026, 11, 20));
    });
  });
}
