// The driver for integration_test/store_screenshots_test.dart: writes each
// screenshot the test takes into $SHOTS_DIR (the workflow's artifact folder).
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final dir = Platform.environment['SHOTS_DIR'] ?? 'build/store-shots';
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      final file = File('$dir/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(bytes);
      return true;
    },
  );
}
