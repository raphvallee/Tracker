import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:tracker_lints/src/hig/hig_rule.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// Typography: text on iOS is 11 pt or larger.
class SmallText extends HigRule {
  SmallText()
    : super(
        const LintCode(
          'small_text',
          'Text of {0} pt is too small to read: the least is 11 on iOS, and 10 '
              'on a desktop.',
          correctionMessage: 'Make it 11 or larger, or say it in fewer words.',
        ),
        // Holds the sizes of phones and desktops side by side. Those in use are
        // checked where they are drawn, by rendered_small_text.
        homes: const ['ui/core/themes/'],
      );

  static const least = 11;
  static const leastOnDesktop = 10;

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addNamedArgument(this, _SmallTextVisitor(this));
}

class _SmallTextVisitor extends SimpleAstVisitor<void> {
  _SmallTextVisitor(this.rule);

  final UiRule rule;

  @override
  void visitNamedArgument(NamedArgument node) {
    final arguments = node.parent;
    if (node.name.lexeme != 'fontSize' ||
        // The height of a line, which draws no text.
        arguments is ArgumentList && calledBy(arguments).name == 'StrutStyle' ||
        _isZoomed(node)) {
      return;
    }
    final sizes = branchesOf(node.argumentExpression).toList();
    // One of several may be the desktop's.
    final least = sizes.length > 1 ? SmallText.leastOnDesktop : SmallText.least;
    for (final size in sizes) {
      final points = numberOf(size);
      // Zero hides it on purpose.
      if (points != null && points > 0 && points < least) {
        rule.reportAtNode(
          size,
          arguments: ['$points'.replaceFirst(RegExp(r'\.0$'), '')],
        );
      }
    }
  }

  /// Whether it is drawn at another size than its own.
  static bool _isZoomed(AstNode node) =>
      node.thisOrAncestorMatching(
        (around) =>
            around is ArgumentList &&
            const {'FittedBox', 'Transform'}.contains(calledBy(around).name),
      ) !=
      null;
}

/// Typography: Ultralight, Thin and Light are hard to read, small text most of
/// all. Text as large as a clock is left alone: from 34 pt, or in a display
/// style of the theme.
class LightFontWeight extends HigRule {
  LightFontWeight()
    : super(
        const LintCode(
          'light_font_weight',
          'A light font weight is hard to read.',
          correctionMessage:
              'Use FontWeight.w400 or heavier. To make text quieter, use '
              'mutedForeground.',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addNamedArgument(this, _LightWeightVisitor(this));
}

class _LightWeightVisitor extends SimpleAstVisitor<void> {
  _LightWeightVisitor(this.rule);

  /// Apple's Large Title.
  static const _large = 34;

  final UiRule rule;

  @override
  void visitNamedArgument(NamedArgument node) {
    final arguments = node.parent;
    if (node.name.lexeme != 'fontWeight' ||
        arguments is! ArgumentList ||
        !const {'TextStyle', 'copyWith'}.contains(calledBy(arguments).name)) {
      return;
    }
    final size = namedArgument(arguments, 'fontSize');
    if (size != null && (numberOf(size) ?? 0) >= _large) return;
    if (arguments.parent case MethodInvocation(:final target?)
        when target.toSource().contains('.display.')) {
      return;
    }
    for (final weight in branchesOf(node.argumentExpression)) {
      final value = constantOf(weight)?.getField('value')?.toIntValue();
      if (value != null && value < 400) rule.reportAtNode(weight);
    }
  }
}

/// Color and Dark Mode: a color has to work in the light and in the dark look,
/// which one written into a page cannot. Black, white and no color at all are
/// left alone: they are shadows, masks and codes for a scanner. So is a color
/// in code that asks which look it is, or calls it the dark or the light one.
class HardcodedColor extends HigRule {
  HardcodedColor()
    : super(
        const LintCode(
          'hardcoded_color',
          'A fixed color cannot follow the light and the dark look.',
          correctionMessage:
              'Use context.theme.colors or TrackerAccents.of(context), or add '
              'the color to ui/core/themes in both looks.',
        ),
        homes: const ['ui/core/themes/'],
      );

  @override
  void register(RuleVisitorRegistry registry) {
    final visitor = _ColorVisitor(this);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addDotShorthandConstructorInvocation(this, visitor)
      ..addSimpleIdentifier(this, visitor);
  }
}

class _ColorVisitor extends SimpleAstVisitor<void> {
  _ColorVisitor(this.rule);

  static final _neutral = RegExp(r'^(transparent|(black|white)\d*)$');
  static final _look = RegExp(r'\b_?(is)?([dD]ark|[lL]ight|[bB]rightness)');

  final UiRule rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) =>
      _check(node, node.argumentList);

  @override
  void visitDotShorthandConstructorInvocation(
    DotShorthandConstructorInvocation node,
  ) => _check(node, node.argumentList);

  void _check(Expression node, ArgumentList arguments) {
    final (:name, :constructor) = calledBy(arguments);
    if (name != 'Color') return;
    final parts = [
      for (final argument in arguments.arguments)
        numberOf(argument.argumentExpression),
    ];
    final (List<double?> rgb, double most) = switch (constructor) {
      'fromARGB' when parts.length == 4 => (parts.sublist(1), 255),
      'fromRGBO' when parts.length == 4 => (parts.sublist(0, 3), 255),
      null || 'new' when parts.length == 1 && parts.single != null => () {
        final value = parts.single!.toInt();
        if (value >> 24 == 0) return (<double?>[0, 0, 0], 255.0);
        return (
          <double?>[
            for (final shift in const [16, 8, 0])
              ((value >> shift) & 0xFF).toDouble(),
          ],
          255.0,
        );
      }(),
      _ => (const <double?>[null], 1),
    };
    // Worked out while the app runs, from a color that has both looks.
    if (rgb.contains(null)) return;
    if (rgb.every((part) => part == 0) || rgb.every((part) => part == most)) {
      return;
    }
    if (!_isOfOneLook(node)) rule.reportAtNode(node);
  }

  /// CupertinoColors is left out: most of those follow the look themselves.
  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element?.enclosingElement?.name == 'Colors' &&
        !_neutral.hasMatch(node.name) &&
        node.thisOrAncestorOfType<Comment>() == null &&
        !_isOfOneLook(node)) {
      rule.reportAtNode(node);
    }
  }

  /// Whether the method, field or function around [node] tells the looks apart.
  static bool _isOfOneLook(AstNode node) {
    final member = node.thisOrAncestorMatching(
      (around) => around is ClassMember || around.parent is CompilationUnit,
    );
    return member != null && _look.hasMatch(member.toSource());
  }
}
