import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// Every options menu is an `AppMenu`: a raw one has to remember to close
/// itself and to color what deletes.
class RawPopoverMenu extends UiRule {
  RawPopoverMenu()
    : super(
        const LintCode(
          'raw_popover_menu',
          'Options menus go through AppMenu, not FPopoverMenu.',
          correctionMessage: 'Use AppMenu with a list of MenuAction (ui/core/ui/app_menu.dart).',
        ),
        homes: const ['core/ui/app_menu.dart'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addNamedType(this, _PopoverMenuVisitor(this));
}

class _PopoverMenuVisitor extends SimpleAstVisitor<void> {
  _PopoverMenuVisitor(this.rule);

  final UiRule rule;

  @override
  void visitNamedType(NamedType node) {
    if (node.name.lexeme == 'FPopoverMenu' && isFrom(node.element, 'forui')) {
      rule.reportAtNode(node);
    }
  }
}

/// Every button in a page's title bar looks the same: the bar draws the one in
/// words, and icons are an `AppIconButton` or an `AppMenu`.
class RawTitleBarButton extends UiRule {
  RawTitleBarButton()
    : super(
        const LintCode(
          'raw_title_bar_button',
          'A title bar has no FButton of its own.',
          correctionMessage:
              "Use CustomAppBar's actionButton for words, and AppIconButton or "
              'AppMenu in trailing for icons (ui/core/ui/custom_app_bar.dart).',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addInstanceCreationExpression(this, _TitleBarVisitor(this));
}

class _TitleBarVisitor extends SimpleAstVisitor<void> {
  _TitleBarVisitor(this.rule);

  final UiRule rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (node.constructorName.type.name.lexeme != 'CustomAppBar') return;
    namedArgument(
      node.argumentList,
      'trailing',
    )?.accept(_TrailingButtons(rule));
  }
}

/// Reports the buttons built in `trailing`, and in the methods of the same file
/// it calls (`trailing: _menu()`).
class _TrailingButtons extends RecursiveAstVisitor<void> {
  _TrailingButtons(this.rule);

  final UiRule rule;
  final Set<Element> _followed = {};

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.constructorName.type;
    if (type.name.lexeme == 'FButton' && isFrom(type.element, 'forui')) {
      rule.reportAtNode(type);
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    super.visitMethodInvocation(node);
    final element = node.methodName.element;
    if (element == null || !_followed.add(element)) return;
    node.root.accept(_BodyOf(element, this));
  }

  // What a press does is not in the bar: it may open a sheet with buttons.
  @override
  void visitFunctionExpression(FunctionExpression node) {}
}

/// Hands the body of the method or function [element] to [visitor].
class _BodyOf extends RecursiveAstVisitor<void> {
  _BodyOf(this.element, this.visitor);

  final Element element;
  final AstVisitor<void> visitor;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.declaredFragment?.element == element) node.body.accept(visitor);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (node.declaredFragment?.element == element) {
      node.functionExpression.body.accept(visitor);
    }
  }
}

/// A part of a page that could not be read is a `LoadError`, so Retry looks
/// the same everywhere.
class RawRetry extends UiRule {
  RawRetry()
    : super(
        const LintCode(
          'raw_retry',
          'A failed load is shown by LoadError, which has the Retry button.',
          correctionMessage: 'Use LoadError (ui/core/ui/load_error.dart).',
        ),
        homes: const ['core/ui/load_error.dart'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addSimpleStringLiteral(this, _RetryVisitor(this));
}

class _RetryVisitor extends SimpleAstVisitor<void> {
  _RetryVisitor(this.rule);

  static final _retry = RegExp(r'^(retry|try again)$', caseSensitive: false);

  final UiRule rule;

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    if (_retry.hasMatch(node.value.trim())) rule.reportAtNode(node);
  }
}

/// Days are picked in a sheet, like every other value: Material's pickers
/// are dialogs.
class RawDateDialog extends UiRule {
  RawDateDialog()
    : super(
        const LintCode(
          'raw_date_dialog',
          'Days are picked in a sheet, not in a dialog.',
          correctionMessage:
              'Use showDaySheet or showDayRangeSheet '
              '(ui/core/ui/day_sheet.dart).',
        ),
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addMethodInvocation(this, _DateDialogVisitor(this));
}

class _DateDialogVisitor extends SimpleAstVisitor<void> {
  _DateDialogVisitor(this.rule);

  static const _dialogs = {'showDatePicker', 'showDateRangePicker'};

  final UiRule rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName;
    if (_dialogs.contains(name.name) && isFrom(name.element, 'material_ui')) {
      rule.reportAtNode(name);
    }
  }
}

/// A toast is either news or a failure, and a failure is also felt: only the
/// shared ones know which.
class RawToast extends UiRule {
  RawToast()
    : super(
        const LintCode(
          'raw_toast',
          'Toasts go through showToast or showFailureToast.',
          correctionMessage:
              'Use showFailureToast for what did not go through, showToast for '
              'the rest (ui/core/ui/toasts.dart).',
        ),
        homes: const ['core/ui/toasts.dart'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addSimpleIdentifier(this, _ToastVisitor(this));
}

class _ToastVisitor extends SimpleAstVisitor<void> {
  _ToastVisitor(this.rule);

  final UiRule rule;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.name == 'showFToast' && isFrom(node.element, 'forui')) {
      rule.reportAtNode(node);
    }
  }
}

/// What the hand feels is named by what happened, so the same thing feels the
/// same everywhere. Looks at all of `lib/`: the tab bar lives in `routing/`.
class RawHaptic extends UiRule {
  RawHaptic()
    : super(
        const LintCode(
          'raw_haptic',
          'Haptics go through Haptics, not HapticFeedback.',
          correctionMessage:
              'Use the Haptics method named after what happened '
              '(ui/core/ui/haptics.dart).',
        ),
        folder: 'lib/',
        homes: const ['ui/core/ui/haptics.dart'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addSimpleIdentifier(this, _HapticVisitor(this));
}

class _HapticVisitor extends SimpleAstVisitor<void> {
  _HapticVisitor(this.rule);

  final UiRule rule;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    // Naming it in an import plays nothing.
    if (node.name == 'HapticFeedback' &&
        node.parent is! Combinator &&
        isFrom(node.element, 'flutter')) {
      rule.reportAtNode(node);
    }
  }
}
