import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:tracker_lints/src/ui_rule.dart';

/// Runs a rule on code, next to stand-ins for the parts of Flutter, of Forui
/// and of the app that the rules know.
abstract class UiRuleTest extends AnalysisRuleTest {
  UiRule createRule();

  @override
  void setUp() {
    rule = createRule();
    newPackage('forui').addFile('lib/forui.dart', '''
class FPopoverMenu {
  FPopoverMenu.tiles();
}
class FColors {
  final int destructive = 0;
  final int error = 0;
}
enum FButtonVariant { primary, destructive }
class FButton {
  const FButton({Object? child, FButtonVariant? variant});
}
void showFToast() {}
''');
    newPackage('material_ui').addFile('lib/material_ui.dart', '''
void showDatePicker() {}
void showDateRangePicker() {}
class TextButton {
  const TextButton();
}
''');
    newPackage('flutter').addFile('lib/services.dart', '''
class HapticFeedback {
  static void vibrate() {}
}
class Icon {
  const Icon(Object? icon);
}
''');
    super.setUp();
    // The stub dart:core has neither class's numbers.
    final core = getFile('${sdkRoot.path}/lib/core/core.dart');
    core.writeAsStringSync(
      core
          .readAsStringSync()
          .replaceFirst('  external DateTime._now();', '''
  external DateTime._now();
  external int get year;
  external int get month;
  external int get day;
  external String toIso8601String();
''')
          .replaceFirst('  int compareTo(Duration other) => 0;', '''
  int compareTo(Duration other) => 0;
  external int get inHours;
  external int get inMinutes;
  external int get inSeconds;
'''),
    );
    newFile('$testPackageLibPath/ui/core/ui/relative_dates.dart', '''
String monthName(int month) => '';
String lengthLabel(Duration length) => '';
''');
    newFile('$testPackageLibPath/ui/core/ui/shared.dart', '''
class Text {
  const Text(String text, {Object? style});
}
enum ConfirmTone { plain, destructive }
void showConfirmSheet({String? confirmLabel, ConfirmTone? tone}) {}
class MenuAction {
  const MenuAction({String? label});
  const MenuAction.destructive({String? label});
}
class AppButton {
  const AppButton({String? label});
  const AppButton.quiet({String? label});
}
class WorkoutSet {
  double weight = 0;
  double reps = 0;
}
extension type const Volume(double kilograms) {}
''');
  }

  static const _imports = '''
// ignore_for_file: unused_import
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:test/ui/core/ui/relative_dates.dart';
import 'package:test/ui/core/ui/shared.dart';
''';

  /// Asserts that [body], in [file] under `lib/`, is reported at each of
  /// [marked], and nowhere else.
  Future<void> check(
    String body, {
    List<String> marked = const [],
    String file = 'ui/feed/widgets/feed_page.dart',
  }) async {
    final path = convertPath('$testPackageLibPath/$file');
    // Read back: on Windows the lines end differently once written.
    final code = newFile(path, '$_imports$body').readAsStringSync();
    await assertDiagnosticsInFile(path, [
      for (final text in marked) lint(code.indexOf(text), text.length),
    ]);
  }
}
