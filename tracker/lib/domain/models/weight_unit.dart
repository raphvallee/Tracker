enum WeightUnit { kilograms, pounds }

/// What a set's weight may be, in kilograms.
const double minimumWeight = -1000;
const double maximumWeight = 10000;

extension WeightUnitLimit on WeightUnit {
  /// The kilogram limits as the same load in this unit, cut to a whole
  /// number so they stay inside and read cleanly.
  double get lowestWeight => fromKilograms(minimumWeight).truncateToDouble();
  double get highestWeight => fromKilograms(maximumWeight).truncateToDouble();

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
