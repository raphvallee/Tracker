// Visual screenshot sweep - 393x852 iPhone 14 Pro logical size. Manual:
// `run-visual-tests.ps1 -Size 393x852 -TextScale 2 -Bold` is how large text
// is looked at on a phone of usual width. One size per file, see
// visual_screenshots_375x667_test.dart.
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/test_helpers.dart';
import 'visual_screenshot_sweep.dart';

void main() {
  setUpAll(initIsarCore);
  testWidgets('capture screens at 393x852 iPhone 14 Pro', (tester) async {
    await captureScreensAt(tester, '393x852-14-pro', 393, 852);
  }, timeout: screenshotTimeout);
}
