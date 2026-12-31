import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// Red for what deletes belongs to the shared widgets: Forui's destructive
/// colors and variants are not used outside `lib/ui/core/`.
class RawDestructiveStyle extends UiRule {
  RawDestructiveStyle()
    : super(
        const LintCode(
          'raw_destructive_style',
          'What deletes gets its red from a shared widget, not by hand.',
          correctionMessage:
              'Use DestructiveButton, DestructiveItem, MenuAction.destructive '
              'or ConfirmTone.destructive; an error text takes colors.error.',
        ),
        homes: const ['core/'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addSimpleIdentifier(this, _DestructiveStyleVisitor(this));
}

class _DestructiveStyleVisitor extends SimpleAstVisitor<void> {
  _DestructiveStyleVisitor(this.rule);

  final UiRule rule;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == 'destructive' && isFrom(node.element, 'forui')) {
      rule.reportAtNode(node);
    }
  }
}

/// Something that says it deletes, removes or discards has to be red.
class DestructiveNotRed extends UiRule {
  DestructiveNotRed()
    : super(
        const LintCode(
          'destructive_not_red',
          "'{0}' is not red.",
          correctionMessage:
              'Use MenuAction.destructive, DestructiveButton, DestructiveItem '
              'or tone: ConfirmTone.destructive.',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) {
    final visitor = _DestructiveLabelVisitor(this);
    registry
      ..addSimpleStringLiteral(this, visitor)
      ..addAdjacentStrings(this, visitor)
      ..addStringInterpolation(this, visitor);
  }
}

class _DestructiveLabelVisitor extends SimpleAstVisitor<void> {
  _DestructiveLabelVisitor(this.rule);

  static final _verb = RegExp(r'^(Delete|Discard|Erase|Remove)\b');

  /// What is pressed, and the arguments that word it.
  static const _pressed = {
    'MenuAction': {'label'},
    'AccentButton': {'label'},
    'AppButton': {'label'},
    'FButton': {'child'},
    'FItem': {'title'},
    'FTile': {'title'},
  };
  static const _questions = {'ConfirmSheet', 'showConfirmSheet', 'askInSheet'};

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
    if (text == null || !_verb.hasMatch(text)) return;

    final spot = wordedArgument(node);
    if (spot == null) return;
    final (:widget, :constructor, :argument, :arguments) = spot;

    final bool red;
    if (_questions.contains(widget) && argument == 'confirmLabel') {
      red = _isDestructive(namedArgument(arguments, 'tone'));
    } else if (_pressed[widget]?.contains(argument) ?? false) {
      red =
          constructor == 'destructive' ||
          _isDestructive(namedArgument(arguments, 'variant'));
    } else {
      return;
    }
    if (!red) {
      rule.reportAtNode(node, arguments: [text.replaceAll('\uFFFC', '...')]);
    }
  }

  /// Read from the source, so a tone picked by a condition counts too.
  static bool _isDestructive(Expression? value) =>
      value?.toSource().contains('destructive') ?? false;
}
