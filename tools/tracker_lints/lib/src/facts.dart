import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:tracker_lints/src/ui_rule.dart';

const _dates = 'core/ui/relative_dates.dart';

/// Dates are worded by `relative_dates.dart` ("Mon 9 Nov, 18:04"), never put
/// together from their numbers and never ISO.
class HandmadeDate extends UiRule {
  HandmadeDate()
    : super(
        const LintCode(
          'handmade_date',
          'Dates and times are worded by relative_dates.dart.',
          correctionMessage:
              'Use shortDateLabel, dateTimeLabel, timeLabel, dayMonthLabel or '
              'monthLabel (ui/core/ui/relative_dates.dart).',
        ),
        homes: const [_dates],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addStringInterpolation(this, _DateVisitor(this));
}

class _DateVisitor extends SimpleAstVisitor<void> {
  _DateVisitor(this.rule);

  static const _parts = {'year', 'month', 'day', 'hour', 'minute'};

  final UiRule rule;

  @override
  void visitStringInterpolation(StringInterpolation node) {
    // One number is fine beside a shared label ("Nov 2025"); two make a date.
    final shown = _membersShown(node, 'DateTime');
    if (shown.contains('toIso8601String') ||
        shown.where(_parts.contains).toSet().length > 1) {
      rule.reportAtNode(node);
    }
  }
}

/// How long something ran is worded by `lengthLabel` ("1 h 5 min").
class HandmadeLength extends UiRule {
  HandmadeLength()
    : super(
        const LintCode(
          'handmade_length',
          'A length of time is worded by lengthLabel.',
          correctionMessage:
              'Use lengthLabel (ui/core/ui/relative_dates.dart), or holdLabel '
              'and restLabel for a hold and a rest.',
        ),
        homes: const [_dates],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addStringInterpolation(this, _LengthVisitor(this));
}

class _LengthVisitor extends SimpleAstVisitor<void> {
  _LengthVisitor(this.rule);

  static const _parts = {'inDays', 'inHours', 'inMinutes', 'inSeconds'};

  final UiRule rule;

  @override
  void visitStringInterpolation(StringInterpolation node) {
    if (_membersShown(node, 'Duration').any(_parts.contains)) {
      rule.reportAtNode(node);
    }
  }
}

/// The members of a dart:core [type] whose value [node] shows. What is handed
/// to a function of `relative_dates.dart` is worded there, so it is left out.
List<String> _membersShown(StringInterpolation node, String type) {
  final members = _Members(type);
  for (final element in node.elements) {
    if (element is InterpolationExpression) element.expression.accept(members);
  }
  return members.found;
}

class _Members extends RecursiveAstVisitor<void> {
  _Members(this.type);

  final String type;
  final List<String> found = [];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final library = node.methodName.element?.library?.uri.path ?? '';
    if (library.endsWith('/$_dates')) return;
    super.visitMethodInvocation(node);
  }

  // A string inside the value is checked on its own.
  @override
  void visitStringInterpolation(StringInterpolation node) {}

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final element = node.element;
    if (element?.enclosingElement?.name == type &&
        (element?.library?.isDartCore ?? false)) {
      found.add(node.name);
    }
  }
}

/// What was lifted is added up by `workingVolumeOf` (warm-ups and timed sets
/// left out) and shown by `formatVolume`.
class HandmadeVolume extends UiRule {
  HandmadeVolume()
    : super(
        const LintCode(
          'handmade_volume',
          'Volume is worked out by SessionFacts and shown by formatVolume.',
          correctionMessage:
              'Use SessionFacts or workingVolumeOf (session_summary.dart), '
              'then formatVolume or liftedLabel (weight_format.dart).',
        ),
        homes: const ['core/ui/weight_format.dart'],
      );

  @override
  void register(RuleVisitorRegistry registry) {
    final visitor = _VolumeVisitor(this);
    registry
      ..addBinaryExpression(this, visitor)
      ..addSimpleIdentifier(this, visitor);
  }
}

class _VolumeVisitor extends SimpleAstVisitor<void> {
  _VolumeVisitor(this.rule);

  final UiRule rule;

  @override
  void visitBinaryExpression(BinaryExpression node) {
    if (node.operator.type != TokenType.STAR) return;
    final names = {_name(node.leftOperand), _name(node.rightOperand)};
    if (names.contains('weight') && names.contains('reps')) {
      rule.reportAtNode(node);
    }
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == 'kilograms' &&
        node.element?.enclosingElement?.name == 'Volume') {
      rule.reportAtNode(node);
    }
  }

  static String? _name(Expression operand) => switch (operand) {
    SimpleIdentifier(:final name) => name,
    PrefixedIdentifier(:final identifier) => identifier.name,
    PropertyAccess(:final propertyName) => propertyName.name,
    PostfixExpression(:final operand) => _name(operand),
    ParenthesizedExpression(:final expression) => _name(expression),
    _ => null,
  };
}
