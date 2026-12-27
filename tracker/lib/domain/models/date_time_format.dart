/// How times of day are written.
enum TimeFormat {
  /// Follows the device's 24-hour switch.
  system,

  /// "6:04 PM".
  twelveHour,

  /// "18:04".
  twentyFourHour,
}

/// Which comes first in a date, the day or the month.
enum DateOrder {
  /// Follows the device's date format.
  system,

  /// "Mon 9 Nov".
  dayFirst,

  /// "Mon, Nov 9".
  monthFirst,
}

/// How dates and times are written now: what Settings says, with what the
/// device is set to filled in.
class DateTimeFormat {
  const DateTimeFormat({required this.hour24, required this.monthFirst});

  final bool hour24;
  final bool monthFirst;

  @override
  bool operator ==(Object other) =>
      other is DateTimeFormat &&
      hour24 == other.hour24 &&
      monthFirst == other.monthFirst;

  @override
  int get hashCode => Object.hash(hour24, monthFirst);
}

/// The regions whose short dates start with the month, or with the year and
/// then the month.
const _monthFirstRegions = {
  // Month first.
  'AS', 'FM', 'GU', 'MH', 'MP', 'PA', 'PH', 'PR', 'PW', 'UM', 'US', 'VI',
  // Year first.
  'BT', 'CA', 'CN', 'HU', 'IR', 'JP', 'KP', 'KR', 'LT', 'MN', 'SE', 'TW', 'ZA',
};

/// Whether dates in [region] (a country code) put the month before the day:
/// a guess, for a device that does not say.
bool monthFirstIn(String? region) => _monthFirstRegions.contains(region);
