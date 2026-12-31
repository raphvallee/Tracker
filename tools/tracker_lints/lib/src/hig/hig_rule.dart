import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// A guideline of Apple's Human Interface Guidelines that can be read from the
/// code. How much breaking it matters is set in `hig.yaml`.
abstract class HigRule extends UiRule {
  HigRule(super.diagnosticCode, {super.homes, super.folder = 'lib/'});

  @override
  String get group => 'hig_lints';
}

/// What [node] always is, or null when that depends on the run.
DartObject? constantOf(Expression node) => node.computeConstantValue()?.value;

/// The constant number [node] is, or null.
double? numberOf(Expression node) {
  final value = constantOf(node);
  return value?.toDoubleValue() ?? value?.toIntValue()?.toDouble();
}

/// The constant words [node] shows, `\uFFFC` standing in for each interpolated
/// value; null when they are worked out elsewhere.
String? wordsOf(Expression node) =>
    shownText(node) ?? constantOf(node)?.toStringValue();

/// [node], or each of the values it picks from.
Iterable<Expression> branchesOf(Expression node) => switch (node) {
  ParenthesizedExpression(:final expression) => branchesOf(expression),
  ConditionalExpression(:final thenExpression, :final elseExpression) => [
    ...branchesOf(thenExpression),
    ...branchesOf(elseExpression),
  ],
  SwitchExpression(:final cases) => [
    for (final branch in cases) ...branchesOf(branch.expression),
  ],
  _ => [node],
};
