enum WeightUnit { kilograms, pounds }

/// What a set's weight may be, in kilograms.
const double minimumWeight = -1000;
const double maximumWeight = 10000;

extension WeightUnitLimit on WeightUnit {
  /// The kilogram limits as the same load in this unit, cut to two decimals
  /// so they stay inside.
  double get lowestWeight => _cut(fromKilograms(minimumWeight));
  double get highestWeight => _cut(fromKilograms(maximumWeight));

  static double _cut(double value) => (value * 100).truncateToDouble() / 100;

  /// How far one step of a weight goes.
  double get weightStep => this == WeightUnit.kilograms ? 2.5 : 5;

  double get heavyWeightThreshold => this == WeightUnit.kilograms ? 500 : 1000;
}

extension WeightUnitLabel on WeightUnit {
  String get label =>
      this == WeightUnit.kilograms ? 'Kilograms (kg)' : 'Pounds (lb)';

  String get symbol => this == WeightUnit.kilograms ? 'kg' : 'lb';

  double fromKilograms(double value) =>
      this == WeightUnit.kilograms ? value : value * 2.2046226218;

  double toKilograms(double value) =>
      this == WeightUnit.kilograms ? value : value / 2.2046226218;
}
