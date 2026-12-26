import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Flutter runs every file under `test/` through this.
///
/// A widget test that waits for real IO in the fake-async zone never ends.
/// Flutter's own limit is 10 minutes, and `flutter test --timeout` does not
/// change it for `testWidgets`. A test that needs longer passes its own
/// `timeout`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  if (binding is AutomatedTestWidgetsFlutterBinding) {
    binding.defaultTestTimeout = const Timeout(Duration(seconds: 60));
  }
  await testMain();
}
