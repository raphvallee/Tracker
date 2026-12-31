import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:tracker_lints/src/hig/hig_rule.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// Toolbars: a title under about 15 characters leaves room for the buttons
/// beside it, so one without any may be longer. A name in it is as long as it
/// is, so only the rest is counted.
class LongTitle extends HigRule {
  LongTitle()
    : super(
        const LintCode(
          'long_title',
          "The page title '{0}' is longer than 15 characters, beside buttons.",
          correctionMessage: 'Name the page in a word or a short phrase.',
        ),
      );

  static const most = 15;

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addNamedArgument(this, _TitleVisitor(this));
}

class _TitleVisitor extends SimpleAstVisitor<void> {
  _TitleVisitor(this.rule);

  final UiRule rule;

  @override
  void visitNamedArgument(NamedArgument node) {
    final arguments = node.parent;
    if (node.name.lexeme != 'title' ||
        arguments is! ArgumentList ||
        calledBy(arguments).name != 'CustomAppBar') {
      return;
    }
    final actions = namedArgument(arguments, 'actions');
    if (actions is! ListLiteral || actions.elements.isEmpty) return;
    for (final title in branchesOf(node.argumentExpression)) {
      final words = wordsOf(title);
      if (words == null) continue;
      if (words.replaceAll('\uFFFC', '').trim().length > LongTitle.most) {
        rule.reportAtNode(
          title,
          arguments: [words.replaceAll('\uFFFC', '...')],
        );
      }
    }
  }
}

/// Alerts and Buttons: a button says what it does. "Yes" makes people read the
/// question again to know. "OK" is left alone: Apple uses it to close an alert
/// that only informs.
class VagueButton extends HigRule {
  VagueButton()
    : super(
        const LintCode(
          'vague_button',
          "'{0}' does not say what the button does.",
          correctionMessage:
              'Start with a verb and name the result: "Keep workout", '
              '"Add gym".',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      _registerLabels(registry, this, (text) => _vague.hasMatch(text.trim()));

  static final _vague = RegExp(
    r'^(yes|no|submit|(click|tap|press) here)[.!]?$',
    caseSensitive: false,
  );
}

/// Alerts: a button title has no ending punctuation. An ellipsis is left
/// alone: it says that something else opens. So are a shortened word and a
/// question, which names the answer a link opens.
class ButtonPunctuation extends HigRule {
  ButtonPunctuation()
    : super(
        const LintCode(
          'button_punctuation',
          "The button '{0}' ends in punctuation.",
          correctionMessage: 'Leave it out: a button is not a sentence.',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) => _registerLabels(
    registry,
    this,
    (text) =>
        _word.hasMatch(text) &&
        _ending.hasMatch(text) &&
        !_shortened.hasMatch(text),
  );

  static final _ending = RegExp(r'([^.]\.|[!:;,])\s*$');
  // A key of a keypad may be a comma alone.
  static final _word = RegExp(r'[\p{L}\d\uFFFC]', unicode: true);
  static final _shortened = RegExp(
    r'\b(approx|avg|etc|hrs?|kg|lbs?|max|mins?|no|secs?|vs|[a-z]'
    r'|jan|feb|mar|apr|aug|sept?|oct|nov|dec)\.\s*$',
    caseSensitive: false,
  );
}

void _registerLabels(
  RuleVisitorRegistry registry,
  UiRule rule,
  bool Function(String text) isWrong,
) {
  final visitor = _LabelVisitor(rule, isWrong);
  registry
    ..addSimpleStringLiteral(rule, visitor)
    ..addAdjacentStrings(rule, visitor)
    ..addStringInterpolation(rule, visitor);
}

class _LabelVisitor extends SimpleAstVisitor<void> {
  _LabelVisitor(this.rule, this.isWrong);

  /// Arguments that are always the words on a button.
  static const _labels = {
    'actionLabel',
    'cancelLabel',
    'confirmLabel',
    'logLabel',
    'secondaryLabel',
  };

  /// Buttons, whose words are their label or their child.
  static final _button = RegExp(
    r'(Button|ButtonIcon|^MenuAction|^DestructiveItem)$',
  );

  final UiRule rule;
  final bool Function(String text) isWrong;

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => _check(node);

  @override
  void visitAdjacentStrings(AdjacentStrings node) => _check(node);

  @override
  void visitStringInterpolation(StringInterpolation node) => _check(node);

  void _check(StringLiteral node) {
    if (node.parent is AdjacentStrings) return;
    final text = shownText(node);
    if (text == null || !isWrong(text) || !_isLabel(node)) return;
    rule.reportAtNode(node, arguments: [text.replaceAll('\uFFFC', '...')]);
  }

  static bool _isLabel(StringLiteral node) {
    // TitleBarAction.text('Edit', ...) has its label first, without a name.
    final parent = node.parent;
    if (parent is ArgumentList) {
      final (:name, :constructor) = calledBy(parent);
      if (name == 'TitleBarAction' && constructor == 'text') return true;
    }
    final spot = wordedArgument(node);
    if (spot == null) return false;
    return _labels.contains(spot.argument) ||
        (spot.argument == 'label' || spot.argument == 'child') &&
            _button.hasMatch(spot.widget ?? '');
  }
}

/// Writing: who is "we", "oops" sounds insincere, and nobody clicks a phone.
/// Only a "we" that does something counts, as "We" is a day too, and only a
/// click that is asked for in words that every device shows.
class UnclearWording extends HigRule {
  UnclearWording()
    : super(
        const LintCode(
          'unclear_wording',
          "'{0}' is not how the app talks to people.",
          correctionMessage:
              'Say what happened ("Could not load the splits", not "We could '
              'not ..." or "Oops"), and "tap" or "choose" for a click.',
        ),
        folder: 'lib/ui/',
      );

  @override
  void register(RuleVisitorRegistry registry) {
    final visitor = _WordingVisitor(this);
    registry
      ..addSimpleStringLiteral(this, visitor)
      ..addAdjacentStrings(this, visitor)
      ..addStringInterpolation(this, visitor);
  }
}

class _WordingVisitor extends SimpleAstVisitor<void> {
  _WordingVisitor(this.rule);

  static final _wrong = RegExp(
    r"(?<![\w'/-])([Ww]e(?=['’](re|ve|ll|d)\b| [a-z])"
    r"|([Oo]ops|[Ww]hoops|[Uu]h-oh)(?![\w'/-]))",
  );
  static final _click = RegExp(
    r'(?<=^|[.!?] )(Double-c|C)lick(?= (a|an|any|here|it|on|the|to) )',
  );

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
    if (text == null || _isForDevelopers(node)) return;
    final word =
        _wrong.firstMatch(text)?[0] ??
        (_isChosen(node) ? null : _click.firstMatch(text)?[0]);
    if (word != null) rule.reportAtNode(node, arguments: [word]);
  }

  /// What goes to the log or into an error is not shown.
  static bool _isForDevelopers(AstNode node) =>
      node.thisOrAncestorMatching(
        (around) => switch (around) {
          ThrowExpression() || Assertion() => true,
          MethodInvocation(:final target, :final methodName) =>
            target?.toSource() == 'AppLog' || methodName.name == 'debugPrint',
          _ => false,
        },
      ) !=
      null;

  /// Whether a condition picks these words: it may be the one for a mouse.
  static bool _isChosen(AstNode node) =>
      node.thisOrAncestorMatching(
        (around) =>
            around is ConditionalExpression ||
            around is SwitchExpression ||
            around is IfStatement ||
            around is IfElement,
      ) !=
      null;
}

/// Accessibility, Cognitive: a button that goes away on a timer is gone before
/// some people have read it, and a screen reader may never reach it.
class VanishingAction extends HigRule {
  VanishingAction()
    : super(
        const LintCode(
          'vanishing_action',
          'The button in this toast goes away by itself.',
          correctionMessage:
              'Use NoticeStrip (ui/core/ui/notice_strip.dart), which waits '
              'while it is held and stays for a screen reader.',
        ),
        homes: const ['ui/core/ui/toasts.dart'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addMethodInvocation(this, _ToastActionVisitor(this));
}

class _ToastActionVisitor extends SimpleAstVisitor<void> {
  _ToastActionVisitor(this.rule);

  static final _button = RegExp(r'\bon(Press|Pressed|Tap):');

  final UiRule rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name != 'showToast') return;
    final beside = namedArgument(node.argumentList, 'suffixBuilder');
    if (beside is! FunctionExpression || !_button.hasMatch(beside.toSource())) {
      return;
    }
    final duration = namedArgument(node.argumentList, 'duration');
    final length = duration == null
        ? null
        : constantOf(duration)?.getField('inMicroseconds')?.toIntValue();
    if (length != null && length >= _stays.inMicroseconds) return;
    rule.reportAtNode(node.methodName);
  }

  /// Long enough to be there until it is put away.
  static const _stays = Duration(minutes: 1);
}
