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

    test('drains from 1 to 0 over the rest', () {
      expect(readRest(Duration.zero, 120).left, 1);
      expect(
        readRest(const Duration(seconds: 30), 120).left,
        closeTo(.75, 1e-9),
      );
      expect(readRest(const Duration(seconds: 120), 120).left, 0);
      expect(readRest(const Duration(seconds: 200), 120).left, 0);
    });

    test('a set logged a moment ahead of the clock reads as just logged', () {
      final reading = readRest(const Duration(seconds: -3), 90);
      expect(reading.seconds, 90);
      expect(reading.done, isFalse);
      expect(reading.left, 1);
    });
  });

  test('rests step by 15 seconds from 0:15 to 10:00', () {
    expect(clampRest(120), 120);
    expect(clampRest(97), 90);
    expect(clampRest(98), 105);
    expect(clampRest(0), 15);
    expect(clampRest(-30), 15);
    expect(clampRest(601), 600);
  });

  test('labels read minutes and seconds', () {
    expect(restLabel(45), '0:45');
    expect(restLabel(90), '1:30');
    expect(restLabel(600), '10:00');
    expect(restLabel(3725), '1:02:05');
    expect(restLabel(-5), '0:00');
  });

  test('a rest of 0 or none follows the default', () {
    expect(ownRest(null), isNull);
    expect(ownRest(0), isNull);
    expect(ownRest(-1), isNull);
    expect(ownRest(90), 90);
  });
}
