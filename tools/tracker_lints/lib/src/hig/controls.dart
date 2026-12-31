import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:tracker_lints/src/hig/hig_rule.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// Segmented controls: about five segments at most on iPhone.
class TooManySegments extends HigRule {
  TooManySegments()
    : super(
        const LintCode(
          'too_many_segments',
          '{0} segments are too many to read and to hit on a phone: five at '
              'most.',
          correctionMessage: 'Offer fewer, or use a menu or a list.',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) => registry.addNamedArgument(
    this,
    _CountVisitor(
      this,
      const {'segments'},
      of: const {'SegmentedControl', 'SettingsSegmentItem'},
    ),
  );
}

/// Tab bars: five tabs at most, or iOS hides the rest behind More.
class TooManyTabs extends HigRule {
  TooManyTabs()
    : super(
        const LintCode(
          'too_many_tabs',
          '{0} tabs do not fit a phone: five at most.',
          correctionMessage: 'Make it a page of one of the other tabs.',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) => registry.addNamedArgument(
    this,
    _CountVisitor(
      this,
      const {'children', 'destinations', 'items'},
      of: const {
        'BottomNavigationBar',
        'CupertinoTabBar',
        'FBottomNavigationBar',
        'NavigationBar',
      },
    ),
  );
}

class _CountVisitor extends SimpleAstVisitor<void> {
  _CountVisitor(this.rule, this.arguments, {required this.of});

  static const _most = 5;

  final UiRule rule;
  final Set<String> arguments;

  /// The widgets to look at.
  final Set<String> of;

  @override
  void visitNamedArgument(NamedArgument node) {
    final call = node.parent;
    if (!arguments.contains(node.name.lexeme) || call is! ArgumentList) return;
    if (!of.contains(calledBy(call).name)) return;
    final list = node.argumentExpression;
    if (list is! ListLiteral) return;
    var count = 0;
    for (final element in list.elements) {
      count += _countOf(element);
    }
    if (count > _most) rule.reportAtNode(list, arguments: ['$count']);
  }

  /// How many [element] adds; what only shows while the app runs counts as
  /// none.
  static int _countOf(CollectionElement element) => switch (element) {
    ForElement(forLoopParts: ForEachParts(:final iterable), :final body) =>
      (constantOf(iterable)?.toListValue()?.length ?? 0) * _countOf(body),
    ForElement() => 0,
    SpreadElement(:final expression) =>
      constantOf(expression)?.toListValue()?.length ?? 0,
    IfElement() || NullAwareElement() => 0,
    _ => 1,
  };
}
