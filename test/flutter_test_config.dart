import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Every test under test/ (decision 144: no check passes by not looking): a
/// tap or a drag that would not reach the widget it names fails the test,
/// instead of printing a warning and going on. A test that means it (a tap
/// while a snack bar goes away) says so with `warnIfMissed: false`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  WidgetController.hitTestWarningShouldBeFatal = true;
  await testMain();
}
