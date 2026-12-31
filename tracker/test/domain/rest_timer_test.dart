import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/services/rest_timer.dart';

void main() {
  group('readRest', () {
    String shown(int ms) {
      final reading = readRest(Duration(milliseconds: ms), 120);
      return '${restLabel(reading.seconds)}${reading.done ? ' done' : ''}';
    }

    test('counts a 2:00 rest down, then up from the full rest', () {
      expect(shown(0), '2:00');
      expect(shown(999), '2:00');
      expect(shown(1000), '1:59');
      expect(shown(2000), '1:58');
      expect(shown(119000), '0:01');
      expect(shown(119999), '0:01');
      expect(shown(120000), '0:00 done', reason: 'it buzzes here');
      expect(shown(120999), '0:00 done');
      expect(shown(121000), '2:01 done', reason: 'never 0:01 again');
      expect(shown(122000), '2:02 done');
      expect(shown(3600000), '1:00:00 done');
    });
  });

  test('a rest is over once, and only for a set that is still resting', () {
    final set = DateTime(2026, 11, 9, 18);
    DateTime? over({
      bool inProgress = true,
      bool logged = true,
      Duration? rest = const Duration(minutes: 2),
      bool holding = false,
    }) => restOverAt(
      inProgress: inProgress,
      lastSetAt: logged ? set : null,
      rest: rest,
      holding: holding,
    );
    expect(over(), DateTime(2026, 11, 9, 18, 2));
    expect(over(inProgress: false), isNull, reason: 'saved or discarded');
    expect(over(logged: false), isNull, reason: 'the set was deleted');
    expect(over(rest: null), isNull, reason: 'the stopwatch');
    expect(over(holding: true), isNull, reason: 'the next set has begun');
  });

  test('a rest of 0 or none follows the default', () {
    expect(ownRest(null), isNull);
    expect(ownRest(0), isNull);
    expect(ownRest(-1), isNull);
    expect(ownRest(90), 90);
  });
}
