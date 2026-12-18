/// Typed times for timed sets (a plank): "90" is 90 seconds, "1:30" (or
/// "1.30", from a decimal keypad) a minute and a half.
library;

/// The longest hold a set can log: three hours.
const double maximumHoldSeconds = 3 * 60 * 60;

/// The seconds in [text], or null when it is no time: plain seconds, or
/// minutes and seconds split by ":" or "." ("1:30", "1.30"), the seconds
/// under 60.
double? parseDuration(String text) {
  final trimmed = text.trim().replaceAll(',', '.');
  if (trimmed.isEmpty) return null;
  final parts = trimmed.split(RegExp('[:.]'));
  if (parts.length > 2 || parts.any((part) => part.isEmpty)) {
    // "1:" or ":30" while typing reads as what is there.
    if (parts.length == 2 && parts.first.isNotEmpty && parts.last.isEmpty) {
      final minutes = int.tryParse(parts.first);
      return minutes == null ? null : minutes * 60.0;
    }
    return null;
  }
  if (parts.length == 1) return int.tryParse(parts.single)?.toDouble();
  final minutes = int.tryParse(parts.first);
  final seconds = int.tryParse(parts.last);
  if (minutes == null || seconds == null || seconds >= 60) return null;
  return minutes * 60.0 + seconds;
}

/// Validates a typed hold: a time from 1 second to [maximumHoldSeconds].
String? requiredDuration(
  String? value, {
  String msg = 'Type a time, like 45 or 1:30',
}) {
  final seconds = parseDuration(value ?? '');
  return seconds != null && seconds >= 1 && seconds <= maximumHoldSeconds
      ? null
      : msg;
}
