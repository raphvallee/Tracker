// Test methods are named the way test_reflective_loader finds them.
// ignore_for_file: non_constant_identifier_names

import 'package:test_reflective_loader/test_reflective_loader.dart';
import 'package:tracker_lints/src/hig/controls.dart';
import 'package:tracker_lints/src/hig/looks.dart';
import 'package:tracker_lints/src/hig/motion.dart';
import 'package:tracker_lints/src/hig/words.dart';
import 'package:tracker_lints/src/ui_rule.dart';

import 'rule_testing.dart';

// Each rule from the Human Interface Guidelines against code that breaks it,
// and against the closest code that does not.

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(SmallTextTest);
    defineReflectiveTests(LightFontWeightTest);
    defineReflectiveTests(HardcodedColorTest);
    defineReflectiveTests(TooManySegmentsTest);
    defineReflectiveTests(TooManyTabsTest);
    defineReflectiveTests(IgnoresReducedMotionTest);
    defineReflectiveTests(LongTitleTest);
    defineReflectiveTests(VagueButtonTest);
    defineReflectiveTests(ButtonPunctuationTest);
    defineReflectiveTests(UnclearWordingTest);
    defineReflectiveTests(VanishingActionTest);
  });
}

abstract class HigRuleTest extends UiRuleTest {
  @override
  void setUp() {
    super.setUp();
    // The stub Duration keeps nothing it is given, unlike the real one.
    final core = getFile('${sdkRoot.path}/lib/core/core.dart');
    core.writeAsStringSync(
      core.readAsStringSync().replaceFirst('int microseconds = 0});', '''
int microseconds = 0}) : inMicroseconds = microseconds + 1000 * milliseconds;
  final int inMicroseconds;
'''),
    );
    newFile('$testPackageLibPath/stubs.dart', '''
class FontWeight {
  const FontWeight(this.value);
  final int value;
  static const w300 = FontWeight(300);
  static const w400 = FontWeight(400);
}
class TextStyle {
  const TextStyle({double? fontSize, FontWeight? fontWeight});
}
class FittedBox {
  const FittedBox({Object? child});
}
class StrutStyle {
  const StrutStyle({double? fontSize});
}
class Color {
  const Color(int value);
  const Color.fromARGB(int a, int r, int g, int b);
}
class Colors {
  static const amber = Color(0xFFFFC107);
  static const black54 = Color(0x8A000000);
  static const transparent = Color(0x00000000);
}
class SegmentedControl {
  const SegmentedControl({List<Object?>? segments});
}
class FBottomNavigationBar {
  const FBottomNavigationBar({List<Object?>? children});
}
class PlanBar {
  const PlanBar({List<Object?>? segments});
}
class ImplicitlyAnimatedWidget {
  const ImplicitlyAnimatedWidget();
}
class AnimatedOpacity extends ImplicitlyAnimatedWidget {
  const AnimatedOpacity({Duration? duration});
}
class ScrollController {
  void animateTo(double to, {Duration? duration}) {}
}
class Motion {
  static bool reduced() => false;
  static Duration of(Duration duration) => duration;
}
class CustomAppBar {
  const CustomAppBar({String? title, List<Object?>? actions});
}
class TitleBarAction {
  const TitleBarAction.text(String label);
}
void showToast(
  String message, {
  Duration duration = const Duration(seconds: 4),
  Object? Function()? suffixBuilder,
}) {}
class Undo {
  const Undo({void Function()? onPress});
}
''');
  }

  @override
  Future<void> check(
    String body, {
    List<String> marked = const [],
    String file = 'ui/feed/widgets/feed_page.dart',
  }) => super.check(
    "import 'package:test/stubs.dart';\n$body",
    marked: marked,
    file: file,
  );
}

@reflectiveTest
class SmallTextTest extends HigRuleTest {
  @override
  UiRule createRule() => SmallText();

  Future<void> test_small() =>
      check('const style = TextStyle(fontSize: 10.5);', marked: ['10.5']);

  Future<void> test_branch() => check(
    'TextStyle at(bool wide) => TextStyle(fontSize: wide ? 12 : 9);',
    marked: ['9'],
  );

  Future<void> test_least() => check('''
const style = TextStyle(fontSize: 11);
TextStyle of(double size) => TextStyle(fontSize: size);
TextStyle at(bool touch) => TextStyle(fontSize: touch ? 11 : 10);
const line = StrutStyle(fontSize: 8);
const hidden = TextStyle(fontSize: 0);
const zoomed = FittedBox(child: Text('PR', style: TextStyle(fontSize: 6)));
''');

  Future<void> test_theme() => check(
    'const style = TextStyle(fontSize: 10);',
    file: 'ui/core/themes/app_themes.dart',
  );
}

@reflectiveTest
class LightFontWeightTest extends HigRuleTest {
  @override
  UiRule createRule() => LightFontWeight();

  Future<void> test_light() => check(
    'const style = TextStyle(fontWeight: FontWeight.w300);',
    marked: ['FontWeight.w300'],
  );

  Future<void> test_shorthand() =>
      check('const style = TextStyle(fontWeight: .w300);', marked: ['.w300']);

  Future<void> test_regular() => check('''
/// Never [FontWeight.w300].
const style = TextStyle(fontWeight: FontWeight.w400);
const clock = TextStyle(fontSize: 64, fontWeight: FontWeight.w300);
TextStyle digits(dynamic type) =>
    type.display.xl8.copyWith(fontWeight: FontWeight.w300);
String nameOf(FontWeight weight) => weight == FontWeight.w300 ? 'Light' : '';
''');
}

@reflectiveTest
class HardcodedColorTest extends HigRuleTest {
  @override
  UiRule createRule() => HardcodedColor();

  Future<void> test_value() =>
      check('const ink = Color(0xFF12A150);', marked: ['Color(0xFF12A150)']);

  Future<void> test_parts() => check(
    'const ink = Color.fromARGB(255, 18, 161, 80);',
    marked: ['Color.fromARGB(255, 18, 161, 80)'],
  );

  Future<void> test_palette() =>
      check('const ink = Colors.amber;', marked: ['amber']);

  Future<void> test_neutral() => check('''
const code = Color(0xFFFFFFFF);
const shadow = Colors.black54;
const none = Colors.transparent;
''');

  Future<void> test_ofOneLook() => check('''
/// Not [Colors.amber].
Color pick(bool dark) => dark ? Colors.amber : const Color(0xFF12A150);
const darkInk = Color(0xFF12A150);
const inks = (light: Color(0xFF12A150), dark: Color(0xFF0A5C2E));
Color ink(bool isDark) {
  if (isDark) return const Color(0xFFEDEDED);
  return const Color(0xFF1B1B1F);
}
''');

  Future<void> test_workedOut() =>
      check('Color fade(int red) => Color.fromARGB(255, red, 0, 0);');

  Future<void> test_theme() => check(
    'const ink = Color(0xFF12A150);',
    file: 'ui/core/themes/tracker_accents.dart',
  );
}

@reflectiveTest
class TooManySegmentsTest extends HigRuleTest {
  @override
  UiRule createRule() => TooManySegments();

  Future<void> test_six() => check(
    'const control = SegmentedControl(segments: [1, 2, 3, 4, 5, 6]);',
    marked: ['[1, 2, 3, 4, 5, 6]'],
  );

  Future<void> test_loop() => check(
    '''
const _all = [1, 2, 3, 4, 5, 6];
final control = SegmentedControl(segments: [for (final one in _all) '\$one']);
''',
    marked: [r"[for (final one in _all) '$one']"],
  );

  Future<void> test_five() => check('''
const control = SegmentedControl(segments: [1, 2, 3, 4, 5]);
const pieces = PlanBar(segments: [1, 2, 3, 4, 5, 6, 7]);
SegmentedControl of(List<int> all) =>
    SegmentedControl(segments: [for (final one in all) '\$one']);
''');
}

@reflectiveTest
class TooManyTabsTest extends HigRuleTest {
  @override
  UiRule createRule() => TooManyTabs();

  Future<void> test_six() => check(
    'const bar = FBottomNavigationBar(children: [1, 2, 3, 4, 5, 6]);',
    marked: ['[1, 2, 3, 4, 5, 6]'],
  );

  Future<void> test_five() => check('''
const bar = FBottomNavigationBar(children: [1, 2, 3, 4, 5]);
const control = SegmentedControl(segments: [1, 2, 3, 4, 5, 6]);
''');
}

@reflectiveTest
class IgnoresReducedMotionTest extends HigRuleTest {
  @override
  UiRule createRule() => IgnoresReducedMotion();

  static const _length = 'Duration(milliseconds: 200)';

  Future<void> test_widget() => check(
    'final fade = AnimatedOpacity(duration: const $_length);',
    marked: ['const $_length'],
  );

  Future<void> test_scroll() => check(
    'void top(ScrollController page) => '
    'page.animateTo(0, duration: const $_length);',
    marked: ['const $_length'],
  );

  Future<void> test_asks() => check('''
final fade = AnimatedOpacity(duration: Motion.of(const $_length));
final still = AnimatedOpacity(duration: Duration.zero);
AnimatedOpacity pick(bool off) =>
    AnimatedOpacity(duration: off ? Duration.zero : const $_length);
Object swap(Object child) =>
    Motion.reduced() ? child : AnimatedOpacity(duration: const $_length);
class Page {
  void top(ScrollController page) => Motion.reduced() ? null : _glide(page);
}
void _glide(ScrollController page) =>
    page.animateTo(0, duration: const $_length);
''');
}

@reflectiveTest
class LongTitleTest extends HigRuleTest {
  @override
  UiRule createRule() => LongTitle();

  Future<void> test_long() => check(
    "const bar = CustomAppBar(title: 'Backup and export', actions: [1]);",
    marked: ["'Backup and export'"],
  );

  Future<void> test_constant() => check(
    '''
class Page {
  static const words = 'Everything about it';
}
const bar = CustomAppBar(title: Page.words, actions: [1]);
''',
    marked: ['Page.words'],
  );

  Future<void> test_short() => check('''
const bar = CustomAppBar(title: 'Rest', actions: [1]);
const alone = CustomAppBar(title: 'Backup and export', actions: []);
CustomAppBar of(String name) => CustomAppBar(title: name, actions: [1]);
CustomAppBar edit(String name) =>
    CustomAppBar(title: 'Edit \$name', actions: [1]);
''');
}

@reflectiveTest
class VagueButtonTest extends HigRuleTest {
  @override
  UiRule createRule() => VagueButton();

  Future<void> test_yes() => check(
    '''
void ask() => showConfirmSheet(confirmLabel: 'Yes');
const button = AppButton(label: 'No');
const action = TitleBarAction.text('Submit');
''',
    marked: ["'Yes'", "'No'", "'Submit'"],
  );

  Future<void> test_says() => check('''
void ask() => showConfirmSheet(confirmLabel: 'Keep workout');
const close = AppButton(label: 'OK');
const answer = Text('Yes');
''');
}

@reflectiveTest
class ButtonPunctuationTest extends HigRuleTest {
  @override
  UiRule createRule() => ButtonPunctuation();

  Future<void> test_ends() => check(
    '''
const button = AppButton(label: 'Add set.');
const action = MenuAction(label: 'Delete graph!');
''',
    marked: ["'Add set.'", "'Delete graph!'"],
  );

  Future<void> test_plain() => check('''
const button = AppButton(label: 'Add set');
const more = AppButton(label: 'Choose...');
const rest = AppButton(label: 'Add 5 min.');
const until = AppButton(label: 'Until Dec.');
const help = AppButton(label: 'What is RIR?');
const key = AppButton(label: ',');
const sentence = Text('Nothing here yet.');
''');
}

@reflectiveTest
class UnclearWordingTest extends HigRuleTest {
  @override
  UiRule createRule() => UnclearWording();

  Future<void> test_wording() => check(
    '''
const a = Text("We couldn't load it");
const b = Text('Oops, that failed');
const c = Text('Click to add');
''',
    marked: ['"We couldn\'t load it"', "'Oops, that failed'", "'Click to add'"],
  );

  Future<void> test_plain() => check('''
const a = Text('Could not load the week');
const b = Text('Tap to add');
const days = ['Mo', 'Tu', 'We', 'Th'];
const week = Text('Mo Tu We Th');
String day(int date) => 'We \$date';
const sound = 'assets/sounds/click.wav';
Never stop() => throw 'Here we need a set';
const click = Text('A click counts the last seconds');
Text add(bool mouse) => Text(mouse ? 'Click a day' : 'Tap a day');
''');
}

@reflectiveTest
class VanishingActionTest extends HigRuleTest {
  @override
  UiRule createRule() => VanishingAction();

  Future<void> test_action() => check(
    "void say() => showToast('Deleted', "
    "suffixBuilder: () => Undo(onPress: () {}));",
    marked: ['showToast'],
  );

  Future<void> test_none() => check('''
void say() => showToast('Saved', suffixBuilder: null);
void mark() => showToast('Saved', suffixBuilder: () => Text('PR'));
void wait() => showToast(
  'Deleted',
  duration: const Duration(milliseconds: 86400000),
  suffixBuilder: () => Undo(onPress: () {}),
);
''');
}
