// Visual screenshot sweep - an iPhone SE (2nd generation) with the text at
// twice its size and Bold Text on: the least room the app is laid out for.
// CI runs it, so a page that stops fitting at large text fails there.
// One size per file: each *_test.dart runs in its own flutter_tester process,
// giving the sweep a fresh libisar native worker pool (see
// visual_screenshot_sweep.dart).
import 'package:flutter_test/flutter_test.dart';

import '../../../testing/test_helpers.dart';
import 'visual_screenshot_sweep.dart';

void main() {
  setUpAll(initIsarCore);
  testWidgets('capture screens at 375x667 iPhone SE, large text', (
    tester,
  ) async {
    await captureScreensAt(
      tester,
      '375x667-se-large-text',
      375,
      667,
      textScale: 2,
    );
  }, timeout: screenshotTimeout);
}
