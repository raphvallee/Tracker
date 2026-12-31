// Every page of the sweep, as an iPhone draws it, against Apple's Human
// Interface Guidelines. One Isar-backed case per file, as for the sizes.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../testing/hig_checks.dart';
import '../../testing/test_helpers.dart';
import 'visual_screenshots/visual_screenshot_sweep.dart';

void main() {
  setUpAll(initIsarCore);
  testWidgets('pages follow the Human Interface Guidelines', (tester) async {
    final checks = HigChecks(tester);
    await captureScreensAt(
      tester,
      'hig',
      375,
      667,
      platform: TargetPlatform.iOS,
      checks: checks,
    );
    checks.finish();
  }, timeout: screenshotTimeout);
}
