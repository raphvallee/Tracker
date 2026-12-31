import 'package:yaml/yaml.dart';

/// What a finding of a rule does.
enum Severity {
  /// Fails check.ps1 and CI.
  error,

  /// Is printed, and passes.
  warn,

  /// The rule does not run.
  off,
}

/// Reads `hig.yaml`: one line for each of [rules], and nothing else. A typo
/// that turned a rule off unseen would be worse than no file at all, so what
/// is not understood throws a [FormatException] that names every problem.
Map<String, Severity> parseSeverities(
  String source, {
  required Set<String> rules,
}) {
  final Object? yaml;
  try {
    yaml = loadYaml(source);
  } on YamlException catch (error) {
    throw FormatException(error.toString());
  }
  if (yaml is! Map) {
    throw const FormatException(
      'Expected a line per rule, like "a_rule: warn".',
    );
  }
  final levels = Severity.values.asNameMap();
  final given = levels.keys.join(', ');
  final problems = [
    for (final MapEntry(:key, :value) in yaml.entries)
      if (!rules.contains(key))
        'There is no rule "$key".'
      else if (!levels.containsKey(value))
        '$key: "$value" is not one of $given.',
    for (final rule in rules)
      if (!yaml.containsKey(rule)) '$rule is missing: give it one of $given.',
  ];
  if (problems.isNotEmpty) throw FormatException(problems.join('\n'));
  return {for (final rule in rules) rule: levels[yaml[rule]]!};
}
