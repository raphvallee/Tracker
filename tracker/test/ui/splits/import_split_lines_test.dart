import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/domain/models/split_draft.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';

void main() {
  test('runs of the same set collapse, warm-ups on their own line', () {
    final lines = setLines(const [
      SharedSet(reps: 10, warmup: true),
      SharedSet(reps: 10, warmup: true),
      SharedSet(reps: 6, maxReps: 8),
      SharedSet(reps: 6, maxReps: 8),
      SharedSet(reps: 6, maxReps: 8),
      SharedSet(reps: 10),
    ]);
    expect(lines, [
      (warmup: true, count: 2, target: const SetTarget(10)),
      (warmup: false, count: 3, target: const SetTarget(6, 8)),
      (warmup: false, count: 1, target: const SetTarget(10)),
    ]);
  });
}
