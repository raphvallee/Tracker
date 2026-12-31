// Visual screenshot sweep - 440x956 iPhone Pro Max logical size, the largest
// phone. Manual: `run-visual-tests.ps1 -Size 440x956 -TextScale 2 -Bold` is
// how large text is looked at. One size per file, see
// visual_screenshots_375x667_test.dart.
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/test_helpers.dart';
import 'visual_screenshot_sweep.dart';

void main() {
  setUpAll(initIsarCore);
  testWidgets('capture screens at 440x956 iPhone Pro Max', (tester) async {
    await captureScreensAt(tester, '440x956-pro-max', 440, 956);
  }, timeout: screenshotTimeout);
}
