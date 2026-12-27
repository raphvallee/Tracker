import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// Every page that asks for an exercise has the same title.
class ExercisePickerTitle extends UiRule {
  ExercisePickerTitle()
    : super(
        const LintCode(
          'exercise_picker_title',
          'A page that asks for an exercise is titled ExercisePickerPage.title.',
          correctionMessage:
              'Open ExercisePickerPage, or use its title '
              '(ui/core/ui/exercise_picker_page.dart).',
        ),
        homes: const ['core/ui/exercise_picker_page.dart'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addSimpleStringLiteral(this, _PickerTitleVisitor(this));
}

class _PickerTitleVisitor extends SimpleAstVisitor<void> {
  _PickerTitleVisitor(this.rule);

  static final _title = RegExp(
    r'^(choose|pick|select) (an? )?exercise$',
    caseSensitive: false,
  );

  final UiRule rule;

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    if (_title.hasMatch(node.value.trim())) rule.reportAtNode(node);
  }
}

/// Titles, labels and buttons are in sentence case: "Go to current workout".
/// Text that ends in a period is prose, which may quote a button ("Copy as
/// text"), so it is left out.
class SentenceCase extends UiRule {
  SentenceCase()
    : super(
        const LintCode(
          'sentence_case',
          "UI text is in sentence case: '{0}' should not have a capital.",
          correctionMessage:
              'Write it in lower case. A name goes in properNames '
              '(tools/tracker_lints/lib/src/wording.dart).',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) {
    final visitor = _SentenceCaseVisitor(this);
    registry
      ..addSimpleStringLiteral(this, visitor)
      ..addAdjacentStrings(this, visitor)
      ..addStringInterpolation(this, visitor);
  }
}

/// Words that keep their capital anywhere.
const properNames = {'Tracker', 'Nov'};

/// Tabs and pages, named as they are on screen. They keep their capital after
/// a lower case word ("Add days in Splits"), not in a title ("New Splits").
const pageNames = {'Feed', 'History', 'Splits', 'Exercises', 'Settings'};

final _prose = RegExp(r'[^.]\.\s*$');

/// The first word that has a capital it should not have, or null.
String? wronglyCapitalized(String text) {
  if (_prose.hasMatch(text)) return null;
  for (final match in _capitalized.allMatches(text)) {
    final word = match[2]!;
    if (properNames.contains(word)) continue;
    if (text.startsWith(' tab', match.end)) continue;
    final before = match[1]!;
    if (pageNames.contains(word) && before == before.toLowerCase()) continue;
    return word;
  }
  return null;
}

/// A capitalized word right after another word, a comma or an interpolated
/// value, so not the start of a sentence, a quote or a line. All capitals
/// (QR, RPE) and a single letter are names, not capitalized words.
final _capitalized = RegExp(
  r"(?<=(?:^|[^\p{L}\p{N}'])([\p{L}\p{N}']+|\uFFFC),? )(\p{Lu}\p{Ll}[\p{L}']*)",
  unicode: true,
);

class _SentenceCaseVisitor extends SimpleAstVisitor<void> {
  _SentenceCaseVisitor(this.rule);

  final UiRule rule;

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => _check(node);

  @override
  void visitAdjacentStrings(AdjacentStrings node) => _check(node);

  @override
  void visitStringInterpolation(StringInterpolation node) => _check(node);

  void _check(StringLiteral node) {
    if (node.parent is AdjacentStrings) return;
    final text = shownText(node);
    if (text == null) return;
    if (wronglyCapitalized(text) case final word?) {
      rule.reportAtNode(node, arguments: [word]);
    }
  }
}
