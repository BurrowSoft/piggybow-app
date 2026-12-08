import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// #213: the app's services hand Delete everything the widget's store
/// (widget_bridge.dart), never the widget's sync, which imports the
/// services. No import cycle between them.
void main() {
  /// The libraries [path] imports, as written in its import lines.
  List<String> importsOf(String path) => [
    for (final m in RegExp(
      r"^import '([^']+)'",
      multiLine: true,
    ).allMatches(File(path).readAsStringSync()))
      m.group(1)!,
  ];

  test('the services reach the widget through widget_bridge.dart, not the '
      'sync', () {
    final imports = importsOf('lib/core/services.dart');
    expect(imports, isNotEmpty);
    expect(imports, contains('../features/widget/widget_bridge.dart'));
    expect(imports.where((i) => i.endsWith('widget_sync.dart')), isEmpty);
  });

  test('widget_bridge.dart imports neither the services nor the sync', () {
    final imports = importsOf('lib/features/widget/widget_bridge.dart');
    expect(imports, isNotEmpty);
    expect(
      imports.where(
        (i) =>
            i.endsWith('core/services.dart') || i.endsWith('widget_sync.dart'),
      ),
      isEmpty,
    );
  });
}
