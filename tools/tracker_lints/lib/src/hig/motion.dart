import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:tracker_lints/src/hig/hig_rule.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// Motion and Accessibility: with Reduce Motion on, things jump to where they
/// end up. Looks at widgets that animate by themselves and at scrolls, which
/// Flutter runs at full length, in a file that never asks. A controller is not
/// looked at: what it moves, and who asked before starting it, is elsewhere.
class IgnoresReducedMotion extends HigRule {
  IgnoresReducedMotion()
    : super(
        const LintCode(
          'ignores_reduced_motion',
          'This moves with Reduce Motion on too.',
          correctionMessage:
              'Take the duration from Motion.of(context, ...), or jump when '
              'Motion.reduced(context) (ui/core/ui/motion.dart).',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) {
    final visitor = _ReducedMotionVisitor(this);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addMethodInvocation(this, visitor);
  }
}

class _ReducedMotionVisitor extends SimpleAstVisitor<void> {
  _ReducedMotionVisitor(this.rule);

  static final _asks = RegExp(
    r'\b(reduced\w*|\w*[rR]educeMotion\w*|\w*[dD]isableAnimations\w*|Motion\.of)\b',
  );

  static const _widgets = {
    'AnimatedCrossFade',
    'AnimatedSize',
    'AnimatedSwitcher',
  };
  static const _scrolls = {
    'animateTo',
    'animateToPage',
    'ensureVisible',
    'nextPage',
    'previousPage',
  };
  static const _scrollables = {
    'PageController',
    'ScrollController',
    'ScrollPosition',
    'Scrollable',
  };

  final UiRule rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.constructorName.element?.enclosingElement;
    if (type == null) return;
    if (_widgets.contains(type.name) ||
        type.allSupertypes.any(
          (parent) => parent.element.name == 'ImplicitlyAnimatedWidget',
        )) {
      _checkDuration(node.argumentList);
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final Element? method = node.methodName.element;
    if (_scrolls.contains(node.methodName.name) &&
        _scrollables.contains(method?.enclosingElement?.name)) {
      _checkDuration(node.argumentList);
    }
  }

  /// A duration that is always the same was not taken from Motion.of.
  void _checkDuration(ArgumentList arguments) {
    final duration = namedArgument(arguments, 'duration');
    if (duration == null) return;
    final lengths = [
      for (final branch in branchesOf(duration))
        constantOf(branch)?.getField('inMicroseconds')?.toIntValue(),
    ];
    // Zero is what one that asked chooses.
    if (lengths.contains(0) || lengths.every((length) => length == null)) {
      return;
    }
    if (!_asks.hasMatch(arguments.root.toSource())) {
      rule.reportAtNode(duration);
    }
  }
}
