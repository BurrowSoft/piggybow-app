import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/router.dart';

import 'helpers.dart';
import 'helpers/fake_backup.dart';

/// F-QA-5: Back up's same-password-again field has its own eye, and each eye
/// shows only its own field. TalkBack: the again eye is a node of its own, as
/// the first field's is (backup_ui_test), never folded into its field.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  setUp(() => FakeBackup().install());

  /// Whether the field under [id] hides what's typed.
  bool hidden(WidgetTester tester, String id) => tester
      .widget<EditableText>(
        find.descendant(of: byId(id), matching: find.byType(EditableText)),
      )
      .obscureText;

  SemanticsFinder eyeNode(String id) =>
      find.semantics.byPredicate((n) => n.identifier == id);

  testWidgets('the again field\'s eye is its own TalkBack node: "Show '
      'password", then "Hide password"', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = TestApp();
    await app.pump(tester, location: MeRoutes.backup);
    expect(byId('backup-again'), findsOneWidget);
    expect(byId('backup-again-show'), findsOneWidget);
    final eye = find.descendant(
      of: byId('backup-again-show'),
      matching: find.byType(IconButton),
    );
    final field = find.descendant(
      of: byId('backup-again'),
      matching: find.byType(EditableText),
    );
    expect(eye, findsOneWidget);
    expect(field, findsOneWidget);
    expect(
      tester.getSemantics(eye).id,
      isNot(tester.getSemantics(field).id),
      reason: 'not folded into the field',
    );
    expect(
      tester.getSemantics(eye),
      isSemantics(
        tooltip: l10n.backupShowPassword,
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(field).label,
      isNot(contains(l10n.backupShowPassword)),
    );
    // What TalkBack's double tap does.
    tester.semantics.tap(eyeNode('backup-again-show'));
    await tester.pump();
    expect(
      tester.getSemantics(eye),
      isSemantics(
        tooltip: l10n.backupHidePassword,
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('each eye shows only its own field', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = TestApp();
    await app.pump(tester, location: MeRoutes.backup);
    expect(byId('backup-show'), findsOneWidget);
    expect(byId('backup-again-show'), findsOneWidget);
    expect(hidden(tester, 'backup-password'), isTrue);
    expect(hidden(tester, 'backup-again'), isTrue);

    tester.semantics.tap(eyeNode('backup-again-show'));
    await tester.pump();
    expect(hidden(tester, 'backup-again'), isFalse, reason: 'its own field');
    expect(hidden(tester, 'backup-password'), isTrue, reason: 'not the other');

    tester.semantics.tap(eyeNode('backup-show'));
    await tester.pump();
    expect(hidden(tester, 'backup-password'), isFalse);
    expect(hidden(tester, 'backup-again'), isFalse);

    tester.semantics.tap(eyeNode('backup-again-show'));
    await tester.pump();
    expect(hidden(tester, 'backup-again'), isTrue);
    expect(hidden(tester, 'backup-password'), isFalse, reason: 'left as it was');
    semantics.dispose();
  });
}
