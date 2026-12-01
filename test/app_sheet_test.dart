import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_dialog.dart';

/// The app's bottom sheets (showAppSheet) open on the root navigator, above
/// the tabs' shell, whichever navigator the screen that opens one is in: so
/// a sheet opened from a tab covers the tab bar and can use the full height
/// inside the safe area.
void main() {
  testWidgets('a sheet opened from a nested navigator (a tab) goes on the '
      'root navigator', (tester) async {
    final nested = GlobalKey<NavigatorState>();
    late BuildContext tab;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Navigator(
            key: nested,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) {
                tab = context;
                return const SizedBox.expand();
              },
            ),
          ),
          bottomNavigationBar: const SizedBox(
            key: ValueKey('tabs'),
            height: 80,
          ),
        ),
      ),
    );
    final root = Navigator.of(tab, rootNavigator: true);
    expect(Navigator.of(tab), same(nested.currentState));
    expect(root, isNot(same(nested.currentState)));

    unawaited(
      showAppSheet<void>(
        context: tab,
        builder: (_) => const SizedBox(key: ValueKey('sheet'), height: 100),
      ),
    );
    await tester.pumpAndSettle();
    final route = ModalRoute.of(
      tester.element(find.byKey(const ValueKey('sheet'))),
    )!;
    expect(route.navigator, same(root), reason: 'above the shell');
    expect(
      tester.getRect(find.byKey(const ValueKey('sheet'))).bottom,
      greaterThan(tester.getRect(find.byKey(const ValueKey('tabs'))).top),
      reason: 'over the tab bar, not above it',
    );
  });
}
