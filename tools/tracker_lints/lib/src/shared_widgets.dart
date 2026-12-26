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
