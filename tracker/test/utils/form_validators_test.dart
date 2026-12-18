import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/utils/duration_input.dart';
import 'package:tracker/utils/form_validators.dart';

void main() {
  test('a time fills in from the right', () {
    const times = {
      '5': ('0:05', 5),
      '45': ('0:45', 45),
      '130': ('1:30', 90),
      // Over 59 seconds typed at once still count as seconds.
      '90': ('0:90', 90),
      '1:30': ('1:30', 90),
      '1:02:05': ('1:02:05', 3725),
    };
    for (final MapEntry(key: text, value: (spelled, seconds))
        in times.entries) {
      expect(spellDuration(text), spelled);
      expect(parseDuration(text), seconds);
    }
    expect(parseDuration('0:00'), isNull);
    expect(requiredDuration('3:00:01'), isNotNull);
  });

  group('requiredWeight', () {
    const message = 'Must be between -1000 and 10000';

    test('accepts the inclusive range, zero and negatives', () {
      expect(requiredWeight('-1000'), isNull);
      expect(requiredWeight('10000'), isNull);
      expect(requiredWeight('0'), isNull);
      expect(requiredWeight('-0.5'), isNull);
      expect(requiredWeight(' 82.25 '), isNull);
    });

    test('rejects values just outside the range', () {
      expect(requiredWeight('-1000.01'), message);
      expect(requiredWeight('10000.01'), message);
      expect(requiredWeight('-1001'), message);
      expect(requiredWeight('10001'), message);
    });
  });

  group('requiredReps', () {
    const message = 'Must be between 0.1 and 2000';

    test('accepts 0.1 to 2000, partial reps included', () {
      expect(requiredReps('5'), isNull);
      expect(requiredReps('0.1'), isNull);
      expect(requiredReps('.5'), isNull);
      expect(requiredReps('2000'), isNull);
    });

    test('rejects values outside the range and non-numeric input', () {
      expect(requiredReps('0.09'), message);
      expect(requiredReps('0'), message);
      expect(requiredReps('-1'), message);
      expect(requiredReps('2000.5'), message);
      expect(requiredReps(null), message);
      expect(requiredReps('abc'), message);
    });
  });
}
