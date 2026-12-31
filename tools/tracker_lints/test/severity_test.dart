import 'dart:io';

import 'package:test/test.dart';
import 'package:tracker_lints/src/runner.dart';
import 'package:tracker_lints/src/severity.dart';

void main() {
  const rules = {'small_text', 'long_title'};

  Matcher fails(List<String> problems) => throwsA(
    isA<FormatException>().having(
      (error) => error.message,
      'message',
      allOf(problems.map(contains).toList()),
    ),
  );

  test('reads a severity for each rule', () {
    expect(
      parseSeverities('''
# Why.
small_text: error # Like this.
long_title: off
''', rules: rules),
      {'small_text': Severity.error, 'long_title': Severity.off},
    );
  });

  test('names every problem at once', () {
    expect(
      () => parseSeverities('smal_text: warn\nlong_title: loud', rules: rules),
      fails([
        'There is no rule "smal_text"',
        'long_title: "loud" is not one of error, warn, off',
        'small_text is missing',
      ]),
    );
  });

  test('a rule without a severity is not off', () {
    expect(
      () => parseSeverities('small_text:\nlong_title: off', rules: rules),
      fails(['small_text: "null"']),
    );
  });

  test('refuses what is not a line per rule', () {
    for (final source in ['', '- small_text', 'small_text: [', 'warn']) {
      expect(() => parseSeverities(source, rules: rules), fails([]));
    }
    expect(
      () => parseSeverities('small_text: off\nsmall_text: warn', rules: rules),
      fails(['Duplicate']),
    );
  });

  test('hig.yaml has every rule, by a name no other rule has', () {
    final names = [
      for (final rule in [...allRules(), ...higRules()]) rule.name,
      ...renderedHigRules,
    ];
    expect(names.toSet(), hasLength(names.length));
    parseSeverities(
      File('hig.yaml').readAsStringSync(),
      rules: {for (final rule in higRules()) rule.name, ...renderedHigRules},
    );
  });

  test('the page checks have the rules the program expects of them', () {
    final checks = File('../../tracker/testing/hig_checks.dart');
    expect(
      RegExp(r"'(rendered_\w+)'")
          .allMatches(checks.readAsStringSync())
          .map((match) => match[1])
          .toSet(),
      renderedHigRules,
    );
  });
}
