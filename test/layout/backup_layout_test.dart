// Feature 21's screens in every layout case: Back up to a file, empty (BK1)
// and with its too-short line (BK2); Restore from a file, choosing (RS1), a
// wrong password (RS2), "Replace everything?" over a journal with notes
// (RS3), and done (RS4); and receipt photos left out of a backup (BK3,
// feature 43). Goldens at 320 dp ×2 and 360 dp ×1, light and dark.
@Tags(['golden'])
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/router.dart';

import '../helpers.dart';
import '../helpers/fake_backup.dart';
import '../helpers/fonts.dart';
import '../helpers/receipt_fakes.dart';
import 'layout_matrix.dart';

void main() {
  setUpAll(loadAppFonts);
  late FakeBackup backup;
  setUp(() => (backup = FakeBackup()).install());

  Finder listIn(String screenId) => find
      .descendant(of: byId(screenId), matching: find.byType(Scrollable))
      .first;

  /// The plan's golden cases: 320 dp ×2, and 360 dp ×1.
  bool takes(LayoutCase c) =>
      c.takesGolden || (c.width == 360 && c.textScale == 1);

  Future<void> open(
    WidgetTester tester,
    LayoutCase c,
    String location, {
    bool withNotes = false,
  }) async {
    setLayout(tester, c);
    final app = TestApp()..prefs.appearance = c.appearance;
    await tester.runAsync(app.openJournal);
    if (withNotes) {
      await tester.runAsync(
        () => app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 4500,
          currency: 'THB',
          localDate: '2026-10-01',
          category: SpendCategory.food,
        ),
      );
    }
    await app.pump(tester, location: location);
  }

  /// Sound in every case; goldens in [takes]'s (a screen's top and end).
  Future<void> check(
    WidgetTester tester,
    LayoutCase c, {
    required String screen,
    required String state,
    required String stateId,
    Finder? scrollable,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await expectSoundLayout(tester, reason: stateId);
    if (!takes(c)) return;
    if (scrollable == null) {
      await expectLayoutGolden(
        tester,
        c,
        screen: screen,
        state: state,
        stateId: stateId,
      );
    } else {
      await expectLayoutGoldens(
        tester,
        c,
        scrollable,
        screen: screen,
        state: state,
        stateId: stateId,
      );
    }
  }

  Future<void> chooseFile(WidgetTester tester, String password) async {
    backup.picked = (
      name: 'piggybow-backup-2026-09-30.piggybow',
      text: await backup.file(tester),
    );
    await tester.tapId('restore-choose');
    await tester.enterId('restore-password', password);
    await tester.tapId('restore-go');
  }

  for (final c in layoutCases) {
    testWidgets('BK1 Back up to a file ($c)', (tester) async {
      await open(tester, c, MeRoutes.backup);
      // That Piggybow can't recover the password: on screen before any
      // scrolling, at every text size.
      expect(
        tester.getRect(byId('backup-no-recovery')).bottom,
        lessThanOrEqualTo(780),
        reason: 'BK1: the no-recovery line is in view',
      );
      await check(
        tester,
        c,
        screen: 'backup',
        state: 'empty',
        stateId: 'BK1',
        scrollable: listIn('backup-screen'),
      );
    });

    testWidgets('BK2 Back up: too short ($c)', (tester) async {
      await open(tester, c, MeRoutes.backup);
      await tester.enterId('backup-password', 'short');
      await tester.enterId('backup-again', 'short');
      // Both eyes in view, the again field's shown (F-QA-5).
      await tester.tapId('backup-again-show');
      await tester.tapId('backup-go');
      tester.expectScreen('backup-screen');
      expect(byId('backup-error'), findsOneWidget);
      await check(
        tester,
        c,
        screen: 'backup',
        state: 'too-short',
        stateId: 'BK2',
        scrollable: listIn('backup-screen'),
      );
    });

    testWidgets('BK3 Back up: receipt photos left out ($c)', (tester) async {
      // Feature 43: two photos, room for one; the screen stays after the
      // share sheet and says so, with Done.
      FakeBackup()
        ..photosMaxBytes = 10
        ..install();
      setLayout(tester, c);
      final app = TestApp(photos: MemoryReceiptPhotos())..prefs.appearance = c.appearance;
      await tester.runAsync(app.openJournal);
      for (final (day, id) in [
        ('2026-09-30', '0f8fad5b-d9cb-469f-a165-70867728950e'),
        ('2026-09-29', '7c9e6679-7425-40de-944b-e07fc1f90ae7'),
      ]) {
        await tester.runAsync(() async {
          final e = await app.journal.addEntry(
            type: EntryType.spent,
            amountMinor: 4500,
            currency: 'THB',
            localDate: day,
            category: SpendCategory.food,
          );
          await app.photos!.save(id, Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9, 0, 0, 0, 0]));
          await app.journal.updateEntry(e.copyWith(photo: id));
        });
      }
      await app.pump(tester, location: MeRoutes.backup);
      await tester.enterId('backup-password', 'correct horse');
      await tester.enterId('backup-again', 'correct horse');
      // In view first (at large text it's below the fold, not built yet),
      // then a plain tap: the button's spinner turns until the file work is
      // done, so the screen never settles before it.
      await tester.revealId('backup-go');
      await tester.pumpAndSettle();
      await tester.tap(byId('backup-go'));
      await tester.pump();
      // The file is written in a real folder: real time for it, frames
      // between.
      for (var i = 0; i < 300 && byId('backup-photos-left-out').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(byId('backup-photos-left-out'), findsOneWidget);
      // Done, under it: at large text, below the fold until scrolled to.
      await tester.revealId('backup-done');
      expect(byId('backup-done'), findsOneWidget);
      await check(
        tester,
        c,
        screen: 'backup',
        state: 'photos-left-out',
        stateId: 'BK3',
        scrollable: listIn('backup-screen'),
      );
    });

    testWidgets('RS1 Restore: choose a file ($c)', (tester) async {
      await open(tester, c, MeRoutes.restore);
      await check(
        tester,
        c,
        screen: 'restore',
        state: 'choose',
        stateId: 'RS1',
        scrollable: listIn('restore-screen'),
      );
    });

    testWidgets('RS2 Restore: a wrong password ($c)', (tester) async {
      await open(tester, c, MeRoutes.restore);
      await chooseFile(tester, 'wrong horse');
      expect(byId('restore-error'), findsOneWidget);
      await check(
        tester,
        c,
        screen: 'restore',
        state: 'wrong-password',
        stateId: 'RS2',
        scrollable: listIn('restore-screen'),
      );
    });

    testWidgets('RS3 Restore: Replace everything? ($c)', (tester) async {
      await open(tester, c, MeRoutes.restore, withNotes: true);
      await chooseFile(tester, 'correct horse');
      expect(byId('restore-replace-body'), findsOneWidget);
      await check(
        tester,
        c,
        screen: 'restore',
        state: 'replace',
        stateId: 'RS3',
      );
    });

    testWidgets('RS4 Restore: done ($c)', (tester) async {
      await open(tester, c, MeRoutes.restore);
      await chooseFile(tester, 'correct horse');
      expect(byId('restore-done'), findsOneWidget);
      await check(
        tester,
        c,
        screen: 'restore',
        state: 'done',
        stateId: 'RS4',
        scrollable: listIn('restore-screen'),
      );
    });
  }
}
