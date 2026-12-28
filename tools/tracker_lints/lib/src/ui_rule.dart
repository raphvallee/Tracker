import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

/// A convention of the app's UI. It only looks at [folder], and not at the
/// [homes]: the files that hold the shared version, which everything else has
/// to go through.
abstract class UiRule extends AnalysisRule {
  UiRule(this.diagnosticCode, {this.homes = const [], this.folder = 'lib/ui/'})
    : super(
        name: diagnosticCode.lowerCaseName,
        description: diagnosticCode.problemMessage,
      );

  @override
  final LintCode diagnosticCode;

  /// Where the rule looks.
  final String folder;

  /// Paths under [folder]; one that ends in a slash is a whole folder.
  final List<String> homes;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final path = context.definingUnit.file.path.replaceAll(r'\', '/');
    final start = path.lastIndexOf('/$folder');
    if (start < 0) return;
    final file = path.substring(start + 1 + folder.length);
    if (homes.any(
      (home) => home.endsWith('/') ? file.startsWith(home) : file == home,
    )) {
      return;
    }
    register(registry);
  }

  void register(RuleVisitorRegistry registry);
}

/// Whether [element] is declared in the package [name].
bool isFrom(Element? element, String name) {
  final uri = element?.library?.uri;
  return uri != null &&
      uri.isScheme('package') &&
      uri.pathSegments.first == name;
}

/// The argument called [name], if it was given.
Expression? namedArgument(ArgumentList arguments, String name) {
  for (final argument in arguments.arguments) {
    if (argument is NamedArgument && argument.name.lexeme == name) {
      return argument.argumentExpression;
    }
  }
  return null;
}

/// The words a string literal shows, `\uFFFC` standing in for each
/// interpolated value; null when [node] is not a string literal.
String? shownText(Expression node) => switch (node) {
  SimpleStringLiteral(:final value) => value,
  AdjacentStrings(:final strings) => strings.map(shownText).join(),
  StringInterpolation(:final elements) => [
    for (final element in elements)
      element is InterpolationString ? element.value : '\uFFFC',
  ].join(),
  _ => null,
};
