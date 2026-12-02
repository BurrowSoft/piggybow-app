import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';
import 'package:piggybow/router.dart';

import 'helpers.dart';
import 'helpers/fake_backup.dart';
import 'helpers/receipt_fakes.dart';

/// Feature 43 on the Back up screen: when receipt photos didn't fit in the
/// file, the screen stays after the share sheet and says how many, where
/// TalkBack reads it out, and Done goes back; with every photo in, it
/// closes as it always has.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const a = '0f8fad5b-d9cb-469f-a165-70867728950e';
  const b = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
  final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9, 0, 0, 0, 0]);

  /// This phone, with a spend and a photo for each of [photoIds], newest
  /// first.
  Future<TestApp> start(WidgetTester tester, List<String> photoIds) async {
    final app = TestApp(photos: MemoryReceiptPhotos());
    await tester.runAsync(app.openJournal);
    var day = 30;
    for (final id in photoIds) {
      await tester.runAsync(() async {
        final e = await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 100,
          currency: 'THB',
          localDate: '2026-09-${day--}',
          category: SpendCategory.food,
        );
        await app.photos!.save(id, jpeg);
        await app.journal.updateEntry(e.copyWith(photo: id));
      });
    }
    await app.pump(tester, location: MeRoutes.backup);
    return app;
  }

  Future<void> backUp(WidgetTester tester) async {
    await tester.enterId('backup-password', 'correct horse');
    await tester.enterId('backup-again', 'correct horse');
    await tester.tap(byId('backup-go'));
    await tester.pump();
  }

  /// Real time for the file work, frames between, until [done].
  Future<void> settleIo(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 300 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(done(), isTrue, reason: 'the file work finished in time');
    await tester.pumpAndSettle();
  }

  testWidgets('photos left out: the screen stays and says how many, read out by '
      'TalkBack; Done goes back to Me', (tester) async {
    final backup = FakeBackup()
      ..photosMaxBytes = 10
      ..install();
    await start(tester, [a, b]);
    await backUp(tester);
    await settleIo(tester, () => byId('backup-photos-left-out').evaluate().isNotEmpty);
    tester.expectScreen('backup-screen');
    expect(backup.shared, ['piggybow-backup-2026-10-02.piggybow']);
    final line = l10n.backupPhotosLeftOut(1);
    expect(find.descendant(of: byId('backup-photos-left-out'), matching: find.text(line)), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text(line),
        matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.liveRegion == true),
      ),
      findsOneWidget,
      reason: 'a live region: TalkBack reads it out',
    );
    expect(byId('backup-error'), findsNothing);
    expect(byId('backup-go'), findsNothing);
    expect(find.descendant(of: byId('backup-done'), matching: find.text(l10n.done)), findsOneWidget);
    await tester.tapId('backup-done');
    await tester.pumpAndSettle();
    tester.expectScreen('me-screen');
  });

  testWidgets('every photo in: the screen closes after the share sheet, as always', (tester) async {
    final backup = FakeBackup()..install();
    await start(tester, [a, b]);
    await backUp(tester);
    await settleIo(tester, () => byId('backup-screen').evaluate().isEmpty);
    expect(backup.shared, hasLength(1));
    tester.expectScreen('me-screen');
  });

  testWidgets('photos left out but the share sheet dismissed: the screen stays as '
      'before, with nothing said', (tester) async {
    final backup = FakeBackup()
      ..photosMaxBytes = 10
      ..shareGoes = false
      ..install();
    await start(tester, [a, b]);
    await backUp(tester);
    await settleIo(
      tester,
      () => backup.shared.isNotEmpty && find.text(l10n.backupAction).evaluate().isNotEmpty,
    );
    tester.expectScreen('backup-screen');
    expect(byId('backup-photos-left-out'), findsNothing);
    expect(byId('backup-go'), findsOneWidget);
  });

  test('the line, as settled: one photo, or photos', () {
    expect(l10n.backupPhotosLeftOut(1), "1 receipt photo didn't fit in the backup file and wasn't included.");
    expect(l10n.backupPhotosLeftOut(3), "3 receipt photos didn't fit in the backup file and weren't included.");
  });

  testWidgets('before a backup, the screen says receipt photos are included, newest first, up to a size limit', (tester) async {
    await start(tester, const []);
    tester.expectScreen('backup-screen');
    expect(byId('backup-photos-included'), findsOneWidget);
    expect(find.text(l10n.backupPhotosIncluded), findsOneWidget);
    expect(l10n.backupPhotosIncluded, 'Receipt photos are included, newest first, up to a size limit.');
  });

  test('in every language, the line says the number: never a "#" left in it', () {
    for (final code in ['en', 'de', 'es', 'fr', 'pt']) {
      final words = lookupAppLocalizations(Locale(code));
      for (final count in [1, 3]) {
        final line = words.backupPhotosLeftOut(count);
        expect(line, startsWith('$count '), reason: '$code $count');
        expect(line, isNot(contains('#')), reason: '$code $count');
      }
    }
  });
}
