enum WeightUnit { kilograms, pounds }

extension WeightUnitLimit on WeightUnit {
  /// What a set's weight may be, the same load in both units: -1000 to 10000
  /// kg. The pound limits are cut to two decimals, inside the kilogram ones.
  double get minimumWeight => this == WeightUnit.kilograms ? -1000 : -2204.62;
  double get maximumWeight => this == WeightUnit.kilograms ? 10000 : 22046.22;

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
