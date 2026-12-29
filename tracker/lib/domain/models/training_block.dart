import 'package:tracker/domain/models/plan_limits.dart';
import 'package:tracker/domain/services/calendar_dates.dart';

/// One training block: a point in time from which a comeback (or any fresh
/// start) counts. Nothing is deleted when a block starts; a block is only a
/// filter over sessions, `session.startTime >= block.start`. Blocks live in
/// the settings JSON, never in Isar, so this is a plain value type.
class TrainingBlock {
  const TrainingBlock({required this.start, this.name, this.carryOverPercent});

  /// The range a [carryOverPercent] is typed in.
  static const minCarryOverPercent = 10;
  static const maxCarryOverPercent = 100;

  /// When the block starts. Sessions from this moment on are in the block.
  final DateTime start;

  /// What the user calls it, when they gave it a name.
  final String? name;

  /// Where weights start for exercises not yet done in the block: this
  /// percent of their last performance before the block. Null counts as
  /// starting blank, like a brand-new exercise.
  final int? carryOverPercent;

  /// This block with [name] as its name; a blank name clears it.
  TrainingBlock withName(String? name) => TrainingBlock(
    start: start,
    name: _cleanName(name),
    carryOverPercent: carryOverPercent,
  );

  Map<String, dynamic> toJson() => {
    'start': start.toUtc().toIso8601String(),
    'name': name,
    'carryOverPercent': carryOverPercent,
  };

  /// Reads a block from saved JSON, tolerantly: null when [json] is not a
  /// map, or its start is missing or not a date a phone can show. A name that
  /// is not text and a carry-over that is not a number in range read as
  /// absent, not as damage.
  static TrainingBlock? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final rawStart = json['start'];
    if (rawStart is! String) return null;
    final start = DateTime.tryParse(rawStart);
    if (start == null || !isPhoneTime(start)) return null;
    final rawName = json['name'];
    final rawCarryOver = json['carryOverPercent'];
    return TrainingBlock(
      start: start.toLocal(),
      name: rawName is String ? _cleanName(rawName) : null,
      carryOverPercent:
          rawCarryOver is num &&
              rawCarryOver >= minCarryOverPercent &&
              rawCarryOver <= maxCarryOverPercent
          ? rawCarryOver.toInt()
          : null,
    );
  }

  static String? _cleanName(String? name) {
    final trimmed = clipText(name ?? '', maxNameLength).trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  bool operator ==(Object other) =>
      other is TrainingBlock &&
      start == other.start &&
      name == other.name &&
      carryOverPercent == other.carryOverPercent;

  @override
  int get hashCode => Object.hash(start, name, carryOverPercent);

  @override
  String toString() =>
      'TrainingBlock(start: $start, name: $name, '
      'carryOverPercent: $carryOverPercent)';
}

/// The current block at [now]: the latest block whose start is not after
/// [now], or null when no block has started yet (everything is in view).
/// On a tie of starts the later entry in [blocks] wins.
TrainingBlock? currentBlockOf(List<TrainingBlock> blocks, DateTime now) {
  TrainingBlock? current;
  for (final block in blocks) {
    if (block.start.isAfter(now)) continue;
    if (current == null || !block.start.isBefore(current.start)) {
      current = block;
    }
  }
  return current;
}
