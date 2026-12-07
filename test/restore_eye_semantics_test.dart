import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/router.dart';

import 'helpers.dart';
import 'helpers/fake_backup.dart';

/// F-87-1b: the restore screen's password eye, as backup_ui_test checks Back
/// up's. TalkBack: the eye is a node of its own, a focusable button that
/// says what it does, and acting on it shows the password. The field's own
/// node doesn't swallow it. (Its own file, beside backup_ui_test.)
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  late FakeBackup backup;

  setUp(() => (backup = FakeBackup()).install());

  testWidgets('restore: the password eye is its own TalkBack node: "Show '
      'password", then "Hide password"', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = TestApp();
    await app.pump(tester, location: MeRoutes.restore);
    // A file picked: the password field and its eye appear.
    backup.picked = (name: 'b.piggybow', text: await backup.file(tester));
    await tester.tapId('restore-choose');
    expect(byId('restore-file'), findsOneWidget);
    expect(byId('restore-password'), findsOneWidget);
    expect(byId('restore-show'), findsOneWidget);

    final eye = find.descendant(of: byId('restore-show'), matching: find.byType(IconButton));
    final field = find.descendant(of: byId('restore-password'), matching: find.byType(EditableText));
    expect(eye, findsOneWidget);
    expect(field, findsOneWidget);
    expect(tester.getSemantics(eye).id, isNot(tester.getSemantics(field).id), reason: 'not folded into the field');
    expect(
      tester.getSemantics(eye),
      isSemantics(tooltip: l10n.backupShowPassword, isButton: true, isFocusable: true, hasTapAction: true),
    );
    expect(tester.getSemantics(field).label, isNot(contains(l10n.backupShowPassword)));
    // What TalkBack's double tap does.
    tester.semantics.tap(find.semantics.byPredicate((n) => n.tooltip == l10n.backupShowPassword));
    await tester.pump();
    expect(
      tester.getSemantics(eye),
      isSemantics(tooltip: l10n.backupHidePassword, isButton: true, isFocusable: true, hasTapAction: true),
    );
    semantics.dispose();
  });
}
