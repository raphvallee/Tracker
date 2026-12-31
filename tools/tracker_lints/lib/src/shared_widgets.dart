import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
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

/// How a button looks follows from what it is for, which only the shared ones
/// know: picked by hand, the same action looked different from page to page.
class RawButton extends UiRule {
  RawButton()
    : super(
        const LintCode(
          'raw_button',
          'Buttons are shared widgets, not {0}.',
          correctionMessage:
              'Use AppButton, .secondary or .quiet for words '
              '(ui/core/ui/app_button.dart), AppIconButton for an icon, '
              'DestructiveButton for what deletes, AccentButton for what '
              'starts or advances a workout.',
        ),
        folder: 'lib/',
        homes: const ['ui/core/ui/'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addNamedType(this, _ButtonVisitor(this));
}

class _ButtonVisitor extends SimpleAstVisitor<void> {
  _ButtonVisitor(this.rule);

  static const _material = {
    'ElevatedButton',
    'FilledButton',
    'FloatingActionButton',
    'IconButton',
    'OutlinedButton',
    'TextButton',
  };

  final UiRule rule;

  @override
  void visitNamedType(NamedType node) {
    final name = node.name.lexeme;
    if (name == 'FButton' && isFrom(node.element, 'forui') ||
        _material.contains(name) && isFrom(node.element, 'material_ui')) {
      rule.reportAtNode(node, arguments: [name]);
    }
  }
}

/// An icon grows with the phone's text, which only `AppIcon` does: a plain
/// one beside a word twice its size reads as a speck. Looks at all of `lib/`:
/// the tab bar lives in `routing/`.
class RawIcon extends UiRule {
  RawIcon()
    : super(
        const LintCode(
          'raw_icon',
          'Icons go through AppIcon, not Icon.',
          correctionMessage:
              'Use AppIcon, which takes the same arguments '
              '(ui/core/ui/app_icon.dart).',
        ),
        folder: 'lib/',
        homes: const ['ui/core/ui/app_icon.dart'],
      );

  @override
  void register(RuleVisitorRegistry registry) =>
      registry.addNamedType(this, _IconVisitor(this));
}

class _IconVisitor extends SimpleAstVisitor<void> {
  _IconVisitor(this.rule);

  final UiRule rule;

  @override
  void visitNamedType(NamedType node) {
    if (node.name.lexeme == 'Icon' && isFrom(node.element, 'flutter')) {
      rule.reportAtNode(node);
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
