import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/superset.dart';
import 'package:tracker/domain/services/superset_order.dart';

class _Row implements SupersetRow<_Row> {
  const _Row(this.name, {this.supersetWithNext = false});

  final String name;

  @override
  final bool supersetWithNext;

  @override
  _Row withSuperset(bool withNext) => _Row(name, supersetWithNext: withNext);
}

/// "a b+c d": a, then b and c as a superset, then d.
List<_Row> _plan(String plan) => [
  for (final run in plan.split(' '))
    for (final (i, name) in run.split('+').indexed)
      _Row(name, supersetWithNext: i < run.split('+').length - 1),
];

String _read(List<_Row> rows) => [
  for (final run in rows.runs)
    rows.sublist(run.start, run.end).map((row) => row.name).join('+'),
].join(' ');

void main() {
  test('every edit of a plan keeps its other supersets whole', () {
    final plan = _plan('a b+c+d e');
    expect(_read(plan), 'a b+c+d e');
    for (final (what, rows, expected) in [
      ('remove first', plan.withoutRow(1), 'a c+d e'),
      ('remove middle', plan.withoutRow(2), 'a b+d e'),
      ('remove last', plan.withoutRow(3), 'a b+c e'),
      ('remove one of two', _plan('a+b c').withoutRow(1), 'a c'),
      ('move over a superset', plan.withRunMoved(0, 1), 'b+c+d a e'),
      ('move a superset', plan.withRunMoved(1, 2), 'a e b+c+d'),
      ('join from above', plan.withRowJoined(0, 2), 'b+c+d+a e'),
      ('join from below', plan.withRowJoined(4, 1), 'a b+c+d+e'),
      ('join one alone', plan.withRowJoined(4, 0), 'a+e b+c+d'),
      ('leave as first', plan.withRowTakenOut(1), 'a b c+d e'),
      ('leave as middle', plan.withRowTakenOut(2), 'a b+d c e'),
      ('leave as last', plan.withRowTakenOut(3), 'a b+c d e'),
      ('leave one of two', _plan('a+b c').withRowTakenOut(1), 'a b c'),
      ('take apart', plan.withRunApart(2), 'a b c d e'),
      ('link on the last row', _plan('a b').sublist(0, 1), 'a'),
    ]) {
      expect(_read(rows), expected, reason: what);
    }
  });

  test('a superset does its warm-ups, then round after round', () {
    // Three sets of one, a warm-up and two sets of the other.
    final order = supersetOrder([
      [false, false, false],
      [true, false, false],
    ]);
    expect(order.map((s) => (s.lane, s.row)), [
      (1, 0),
      (0, 0),
      (1, 1),
      (0, 1),
      (1, 2),
      (0, 2),
    ]);
    expect(order.map((s) => s.round), [0, 1, 1, 2, 2, 3]);
  });
}
