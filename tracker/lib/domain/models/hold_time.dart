/// A hold of [seconds] as a clock: "0:45", "1:30", "1:02:05".
String holdLabel(num seconds) {
  final total = seconds.round().abs();
  final h = total ~/ 3600;
  final m = total ~/ 60 % 60;
  final s = (total % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}
