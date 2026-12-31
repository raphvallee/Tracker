// Test methods are named the way test_reflective_loader finds them.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';
import 'package:tracker_lints/src/destructive.dart';
import 'package:tracker_lints/src/facts.dart';
import 'package:tracker_lints/src/shared_widgets.dart';
import 'package:tracker_lints/src/ui_rule.dart';
import 'package:tracker_lints/src/wording.dart';

// Each rule against the code that once broke its convention, and against the
// code the app has instead.

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(RawPopoverMenuTest);
    defineReflectiveTests(RawButtonTest);
    defineReflectiveTests(RawIconTest);
    defineReflectiveTests(RawDestructiveStyleTest);
    defineReflectiveTests(DestructiveNotRedTest);
    defineReflectiveTests(RawRetryTest);
    defineReflectiveTests(RawDateDialogTest);
    defineReflectiveTests(RawToastTest);
    defineReflectiveTests(RawHapticTest);
    defineReflectiveTests(HandmadeDateTest);
    defineReflectiveTests(HandmadeLengthTest);
    defineReflectiveTests(HandmadeVolumeTest);
    defineReflectiveTests(ExercisePickerTitleTest);
    defineReflectiveTests(SentenceCaseTest);
  });
}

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
  const Text(String text);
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

@reflectiveTest
class RawPopoverMenuTest extends UiRuleTest {
  @override
  UiRule createRule() => RawPopoverMenu();

  static const _menu = 'final menu = FPopoverMenu.tiles();';

  Future<void> test_page() => check(_menu, marked: ['FPopoverMenu']);

  Future<void> test_home() => check(_menu, file: 'ui/core/ui/app_menu.dart');

  Future<void> test_outsideUi() => check(_menu, file: 'data/menu.dart');
}

@reflectiveTest
class RawButtonTest extends UiRuleTest {
  @override
  UiRule createRule() => RawButton();

  static const _button = 'const button = FButton();';

  Future<void> test_page() => check(_button, marked: ['FButton']);

  Future<void> test_material() =>
      check('const button = TextButton();', marked: ['TextButton']);

  Future<void> test_routing() =>
      check(_button, marked: ['FButton'], file: 'routing/home_page.dart');

  Future<void> test_home() =>
      check(_button, file: 'ui/core/ui/app_button.dart');

  Future<void> test_shared() =>
      check("const button = AppButton.quiet(label: 'Add set');");
}

@reflectiveTest
class RawDestructiveStyleTest extends UiRuleTest {
  @override
  UiRule createRule() => RawDestructiveStyle();

  Future<void> test_color() => check(
    'int red(FColors colors) => colors.destructive;',
    marked: ['destructive'],
  );

  Future<void> test_variantShorthand() => check(
    'const button = FButton(variant: .destructive);',
    marked: ['destructive'],
  );

  Future<void> test_shared() => check('''
const action = MenuAction.destructive();
const tone = ConfirmTone.destructive;
int red(FColors colors) => colors.error;
''');
}

@reflectiveTest
class DestructiveNotRedTest extends UiRuleTest {
  @override
  UiRule createRule() => DestructiveNotRed();

  Future<void> test_menu() => check(
    "const action = MenuAction(label: 'Delete graph');",
    marked: ["'Delete graph'"],
  );

  Future<void> test_menuShorthand() => check(
    "const MenuAction action = .new(label: 'Delete graph');",
    marked: ["'Delete graph'"],
  );

  Future<void> test_button() => check(
    "const button = FButton(child: Text('Discard'));",
    marked: ["'Discard'"],
  );

  Future<void> test_sharedButton() => check(
    "const button = AppButton.quiet(label: 'Discard');",
    marked: ["'Discard'"],
  );

  Future<void> test_question() => check(
    '''
void ask(int changes) => showConfirmSheet(
  confirmLabel: changes == 1 ? 'Discard change' : 'Discard all',
);
''',
    marked: ["'Discard change'", "'Discard all'"],
  );

  Future<void> test_red() => check('''
const action = MenuAction.destructive(label: 'Delete graph');
const other = MenuAction(label: 'Edit graph');
void ask() => showConfirmSheet(
  confirmLabel: 'Delete graph',
  tone: ConfirmTone.destructive,
);
''');
}

@reflectiveTest
class RawRetryTest extends UiRuleTest {
  @override
  UiRule createRule() => RawRetry();

  static const _retry = "const retry = Text('Retry');";

  Future<void> test_page() => check(_retry, marked: ["'Retry'"]);

  Future<void> test_home() => check(_retry, file: 'ui/core/ui/load_error.dart');
}

@reflectiveTest
class RawDateDialogTest extends UiRuleTest {
  @override
  UiRule createRule() => RawDateDialog();

  Future<void> test_day() =>
      check('void pick() => showDatePicker();', marked: ['showDatePicker']);

  Future<void> test_range() => check(
    'void pick() => showDateRangePicker();',
    marked: ['showDateRangePicker'],
  );
}

@reflectiveTest
class RawToastTest extends UiRuleTest {
  @override
  UiRule createRule() => RawToast();

  static const _toast = 'void say() => showFToast();';

  Future<void> test_page() => check(_toast, marked: ['showFToast']);

  Future<void> test_home() => check(_toast, file: 'ui/core/ui/toasts.dart');
}

@reflectiveTest
class RawIconTest extends UiRuleTest {
  @override
  UiRule createRule() => RawIcon();

  static const _icon = 'Object mark() => const Icon(null);';

  Future<void> test_page() => check(_icon, marked: ['Icon']);

  Future<void> test_routing() =>
      check(_icon, marked: ['Icon'], file: 'routing/home_page.dart');

  Future<void> test_home() => check(_icon, file: 'ui/core/ui/app_icon.dart');
}

@reflectiveTest
class RawHapticTest extends UiRuleTest {
  @override
  UiRule createRule() => RawHaptic();

  static const _haptic = 'void buzz() => HapticFeedback.vibrate();';

  Future<void> test_page() => check(_haptic, marked: ['HapticFeedback']);

  Future<void> test_routing() =>
      check(_haptic, marked: ['HapticFeedback'], file: 'routing/tab_glow.dart');

  Future<void> test_home() => check(_haptic, file: 'ui/core/ui/haptics.dart');
}

@reflectiveTest
class HandmadeDateTest extends UiRuleTest {
  @override
  UiRule createRule() => HandmadeDate();

  Future<void> test_numbers() => check(
    r'''
String pad(int value) => '';
String label(DateTime date) =>
    '${date.year}-${pad(date.month)}-${pad(date.day)}';
''',
    marked: [r"'${date.year}-${pad(date.month)}-${pad(date.day)}'"],
  );

  Future<void> test_iso() => check(
    r"String label(DateTime date) => 'On ${date.toIso8601String()}';",
    marked: [r"'On ${date.toIso8601String()}'"],
  );

  Future<void> test_sharedLabel() => check(r'''
String month(DateTime date) => '${monthName(date.month)} ${date.year}';
String day(DateTime date) => '${date.day}';
''');
}

@reflectiveTest
class HandmadeLengthTest extends UiRuleTest {
  @override
  UiRule createRule() => HandmadeLength();

  Future<void> test_numbers() => check(
    r"String label(Duration d) => '${d.inHours}h ${d.inMinutes % 60}m';",
    marked: [r"'${d.inHours}h ${d.inMinutes % 60}m'"],
  );

  Future<void> test_sharedLabel() => check(r'''
String label(Duration d) => 'Took ${lengthLabel(d)}';
int seconds(Duration d) => d.inSeconds;
''');
}

@reflectiveTest
class HandmadeVolumeTest extends UiRuleTest {
  @override
  UiRule createRule() => HandmadeVolume();

  Future<void> test_product() => check(
    'double volume(WorkoutSet set) => set.weight * set.reps;',
    marked: ['set.weight * set.reps'],
  );

  Future<void> test_kilograms() => check(
    'double raw(Volume volume) => volume.kilograms;',
    marked: ['kilograms'],
  );

  Future<void> test_other() =>
      check('double half(WorkoutSet set) => set.weight * 0.5;');
}

@reflectiveTest
class ExercisePickerTitleTest extends UiRuleTest {
  @override
  UiRule createRule() => ExercisePickerTitle();

  Future<void> test_titles() => check(
    "const titles = ['Select exercise', 'Pick an exercise'];",
    marked: ["'Select exercise'", "'Pick an exercise'"],
  );

  Future<void> test_other() =>
      check("const label = 'Choose another exercise';");
}

@reflectiveTest
class SentenceCaseTest extends UiRuleTest {
  @override
  UiRule createRule() => SentenceCase();

  Future<void> test_titles() => check(
    r'''
const button = 'Go to Current Workout';
String title(String name) => 'Edit $name Set';
''',
    marked: ["'Go to Current Workout'", r"'Edit $name Set'"],
  );

  Future<void> test_wording() async {
    for (final wrong in const {
      'New Exercise': 'Exercise',
      'New Splits': 'Splits',
      'Open Tracker Now': 'Now',
    }.entries) {
      expect(wronglyCapitalized(wrong.key), wrong.value);
    }
    for (final right in const [
      'New exercise',
      'Show QR code',
      'RPE or RIR',
      'Add days in Splits',
      'Up next in the Workout tab',
      'Shared from Tracker',
      'Warm-up · Working set',
      'Try Show QR code or Copy as text.',
    ]) {
      expect(wronglyCapitalized(right), isNull, reason: right);
    }
  }
}
