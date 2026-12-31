// Visual screenshot sweep - 375x667 iPhone SE (2nd generation) logical size.
// CI runs this overflow sweep and its large-text twin; the other sizes are
// manual.
// One size per file: each *_test.dart runs in its own flutter_tester process,
// giving the sweep a fresh libisar native worker pool (see
// visual_screenshot_sweep.dart).
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/test_helpers.dart';
import 'visual_screenshot_sweep.dart';

void main() {
  setUpAll(initIsarCore);
  testWidgets('capture screens at 375x667 iPhone SE', (tester) async {
    await captureScreensAt(tester, '375x667-se', 375, 667);
  }, timeout: screenshotTimeout);
}
