// Visual screenshot sweep - 402x874 iPhone 18 Pro logical size. Manual: the
// before and after images of a release (docs/operations/05_release.md). One
// size per file, see visual_screenshots_375x667_test.dart.
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/test_helpers.dart';
import 'visual_screenshot_sweep.dart';

void main() {
  setUpAll(initIsarCore);
  testWidgets('capture screens at 402x874 iPhone 18 Pro', (tester) async {
    await captureScreensAt(tester, '402x874-18-pro', 402, 874);
  }, timeout: screenshotTimeout);
}
