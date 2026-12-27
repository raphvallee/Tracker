// Visual screenshot sweep - 1280x720 default window. Manual only; CI runs the
// 375x667 iPhone SE sweep. One size per file: each *_test.dart runs in its own
// flutter_tester process, giving the sweep a fresh libisar native worker pool
// (see visual_screenshot_sweep.dart).
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/test_helpers.dart';
import 'visual_screenshot_sweep.dart';

void main() {
  setUpAll(initIsarCore);
  testWidgets('capture screens at 1280x720-default', (tester) async {
    await captureScreensAt(tester, '1280x720-default', 1280, 720);
  }, timeout: screenshotTimeout);
}
