import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/draft_restore.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/entry_draft.dart';
import 'package:piggybow/journal/receipt_picker.dart';
import 'package:piggybow/wants/want.dart';

import 'app_lock_test.dart' show FakeBiometrics;
import 'helpers.dart';
import 'helpers/receipt_fakes.dart';

/// A photo the sheet shows (decodable, so its thumbnail draws).
final _pictures = <int, Uint8List>{};
Uint8List picture(int n) => _pictures.putIfAbsent(n, () => receiptPicture(width: 300 + n));

/// Feature 43: Android may close Piggybow while the camera app is open. The
/// sheet keeps what was typed as a draft while the camera is out; at the
/// next start it comes back as it was, with the photo the camera took, and
/// behind the lock screen when the lock is on.
void main() {
  late MemoryReceiptPhotos photos;
  late FakeReceiptPicker picker;
  late MemoryDraftFile drafts;

  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
  }

  TestApp appFor({AppLock? lock, bool german = false}) {
    photos = MemoryReceiptPhotos();
    picker = FakeReceiptPicker();
    drafts = MemoryDraftFile();
    return german
        ? TestApp(
            photos: photos,
            receiptPicker: picker,
            drafts: drafts,
            shippedLocales: AppConfig.shippedLanguages,
            deviceLanguage: 'de',
            deviceCountry: 'DE',
            deviceLocaleName: 'de_DE',
            currency: 'EUR',
          )
        : TestApp(photos: photos, receiptPicker: picker, drafts: drafts, appLock: lock);
  }

  /// A start after Android closed the app during a pick: [draft] kept, then
  /// what main does (restoreDraft), then the app.
  Future<void> startWith(WidgetTester tester, TestApp app, EntryDraft draft) async {
    await tester.runAsync(app.openJournal);
    await tester.runAsync(() => app.journal.saveDraft(draft));
    final back = await tester.runAsync(() => restoreDraft(journal: app.journal, picker: picker));
    app.services.pendingDraft.value = back;
    await app.pump(tester);
  }

  String amountText(WidgetTester tester) => tester
      .widget<TextField>(find.descendant(of: byId('add-amount'), matching: find.byType(TextField)))
      .controller!
      .text;

  String noteText(WidgetTester tester) => tester
      .widget<TextField>(find.descendant(of: byId('add-note'), matching: find.byType(TextField)))
      .controller!
      .text;

  Future<List<Entry>> entries(WidgetTester tester, TestApp app) async => (await tester.runAsync(app.journal.entries))!;

  /// Lets the journal's unawaited work finish (a discarded photo).
  Future<void> settleStore(WidgetTester tester) =>
      tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));

  const market = EntryDraft(
    type: EntryType.spent,
    amount: '45',
    category: SpendCategory.food,
    note: 'Market',
    date: '2026-10-01',
  );

  testWidgets('Take a photo: while the camera is out the sheet is kept as a draft, gone once it answers', (tester) async {
    phone(tester);
    final app = appFor();
    await app.pump(tester);
    await tester.tapId('tab-timeline');
    await tester.tapId('tl-empty-add');
    await tester.enterId('add-amount', '45');
    await tester.tapId('add-cat-food');
    await tester.revealId('add-note');
    await tester.enterId('add-note', 'Market');
    String? whileOut;
    picker.onPick = () => whileOut = drafts.text;
    picker.answers.add(ReceiptPicked(picture(7)));
    await tester.tapId('add-photo');
    await tester.tapId('photo-take');
    await tester.pumpAndSettle();
    expect(whileOut, isNotNull, reason: 'kept while the camera was out');
    final kept = EntryDraft.fromJson(jsonDecode(whileOut!));
    expect(kept?.type, EntryType.spent);
    expect(kept?.editing, isNull);
    expect(kept?.amount, '45');
    expect(kept?.category, SpendCategory.food);
    expect(kept?.note, 'Market');
    expect(kept?.photo, isNull);
    await settleStore(tester);
    expect(drafts.text, isNull, reason: 'gone once the pick answered');
    expect(byId('photo-thumb'), findsOneWidget);
  });

  testWidgets("a start with a draft and the camera's photo: the Add sheet as typed, with the photo; Add keeps them", (tester) async {
    phone(tester);
    final app = appFor();
    picker.lost = ReceiptPicked(picture(7));
    await startWith(tester, app, market);
    expect(find.byType(EntrySheet), findsOneWidget, reason: 'the sheet again');
    expect(amountText(tester), '45');
    expect(noteText(tester), 'Market');
    expect(byId('photo-thumb'), findsOneWidget);
    expect(picker.sweeps, 1, reason: "the picker's leftovers swept, as at every start");
    await settleStore(tester);
    expect(drafts.text, isNull, reason: 'the sheet has it now');
    await tester.tapId('add-submit');
    await settleStore(tester);
    final saved = (await entries(tester, app)).single;
    expect(saved.amountMinor, 4500);
    expect(saved.category, SpendCategory.food);
    expect(saved.note, 'Market');
    expect(saved.localDate, '2026-10-01');
    expect(saved.photo, isNotNull);
    expect(photos.files.keys, [saved.photo]);
    expect(photos.files[saved.photo], picture(7));
  });

  testWidgets('German: the amount comes back as typed, "1234,5", and is added as 1234,50 €', (tester) async {
    phone(tester);
    final app = appFor(german: true);
    await startWith(
      tester,
      app,
      const EntryDraft(
        type: EntryType.spent,
        amount: '1234,5',
        currency: 'EUR',
        category: SpendCategory.food,
        date: '2026-10-01',
      ),
    );
    expect(find.byType(EntrySheet), findsOneWidget, reason: 'the sheet again');
    expect(amountText(tester), '1234,5');
    await tester.tapId('add-submit');
    await settleStore(tester);
    final saved = (await entries(tester, app)).single;
    expect(saved.amountMinor, 123450);
    expect(saved.currency, 'EUR');
  });

  testWidgets('an edit: the Edit sheet for that entry, with the change typed; Save keeps it', (tester) async {
    phone(tester);
    final app = appFor();
    await tester.runAsync(app.openJournal);
    final lunch = (await tester.runAsync(
      () => app.journal.addEntry(
        type: EntryType.spent,
        amountMinor: 4500,
        currency: 'THB',
        localDate: '2026-09-28',
        category: SpendCategory.food,
        note: 'Lunch',
      ),
    ))!;
    await startWith(
      tester,
      app,
      EntryDraft(
        type: EntryType.spent,
        editing: lunch.id,
        amount: '45',
        currency: 'THB',
        category: SpendCategory.food,
        note: 'Lunch with Ana',
        date: '2026-09-28',
      ),
    );
    final sheet = find.byType(EntrySheet);
    expect(sheet, findsOneWidget, reason: 'the sheet again');
    expect(tester.widget<EntrySheet>(sheet).editing?.id, lunch.id);
    expect(noteText(tester), 'Lunch with Ana');
    await tester.tapId('edit-save');
    await settleStore(tester);
    final saved = (await entries(tester, app)).single;
    expect(saved.id, lunch.id);
    expect(saved.note, 'Lunch with Ana');
    expect(saved.amountMinor, 4500);
  });

  testWidgets('an edit whose entry was deleted meanwhile: no sheet; the draft and the photos it picked go', (tester) async {
    phone(tester);
    final app = appFor();
    await tester.runAsync(app.openJournal);
    final unsaved = (await tester.runAsync(() => app.journal.savePhoto(picture(3))))!;
    await startWith(
      tester,
      app,
      EntryDraft(type: EntryType.spent, editing: 'entry-99', amount: '45', photo: unsaved, picked: {unsaved}),
    );
    await settleStore(tester);
    tester.expectScreen('home-screen');
    expect(find.byType(EntrySheet), findsNothing);
    expect(drafts.text, isNull, reason: 'the draft goes');
    expect(photos.files.keys, isNot(contains(unsaved)), reason: 'its unsaved photo goes');
  });

  testWidgets('closed without Add: the photo it brought back is discarded, as any picked one', (tester) async {
    phone(tester);
    final app = appFor();
    picker.lost = ReceiptPicked(picture(7));
    await startWith(tester, app, market);
    expect(find.byType(EntrySheet), findsOneWidget, reason: 'the sheet again');
    expect(photos.files, hasLength(1));
    await tester.tapId('add-back');
    await settleStore(tester);
    expect(await entries(tester, app), isEmpty);
    expect(photos.files, isEmpty);
  });

  testWidgets('with the lock on: the lock screen first, then the sheet as typed', (tester) async {
    phone(tester);
    final lock = AppLock(
      store: MemorySecretStore(),
      biometrics: FakeBiometrics()..has = false,
      firstRun: MemoryFirstRunMarker(),
      iterations: 50,
    );
    await tester.runAsync(() => lock.setPin('2468'));
    lock.lockNow();
    final app = appFor(lock: lock);
    await startWith(tester, app, market);
    for (var i = 0; i < 100 && byId('lock-screen').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    tester.expectScreen('lock-screen');
    for (final digit in '2468'.split('')) {
      await tester.tap(byId('pin-key-$digit'));
      await tester.pump();
    }
    await tester.tap(byId('pin-key-ok'));
    await tester.pumpAndSettle();
    expect(byId('lock-screen'), findsNothing);
    expect(find.byType(EntrySheet), findsOneWidget, reason: 'the sheet again');
    expect(noteText(tester), 'Market');
  });

  group('"Yes, add it" on a want', () {
    Future<void> settle(WidgetTester tester, Finder f) async {
      for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    /// Boots, on the wait list since yesterday: Home asks about it today.
    Future<Want> boots(WidgetTester tester, TestApp app) async => (await tester.runAsync(
      () => app.journal.addWant(name: 'Boots', amountMinor: 120000, currency: 'THB', waitDays: 1, today: '2026-10-01'),
    ))!;

    testWidgets('while the camera is out, the draft names the want; Add then answers it', (tester) async {
      phone(tester);
      final app = appFor();
      await tester.runAsync(app.openJournal);
      final want = await boots(tester, app);
      await app.pump(tester);
      await settle(tester, byId('home-want'));
      await tester.tapId('home-want-yes');
      await settle(tester, byId('add-amount'));
      await tester.tapId('add-cat-shopping');
      String? whileOut;
      picker.onPick = () => whileOut = drafts.text;
      picker.answers.add(ReceiptPicked(picture(7)));
      await tester.revealId('add-photo');
      await tester.tapId('add-photo');
      await tester.tapId('photo-take');
      await tester.pumpAndSettle();
      expect(whileOut, isNotNull, reason: 'kept while the camera was out');
      final kept = EntryDraft.fromJson(jsonDecode(whileOut!));
      expect(kept?.note, 'Boots');
      expect(kept?.wantId, want.id);
      await tester.tapId('add-submit');
      await settleStore(tester);
      await tester.pumpAndSettle();
      final saved = (await entries(tester, app)).single;
      final answered = (await tester.runAsync(app.journal.wants))!.single;
      expect(answered.status, WantStatus.added);
      expect(answered.entryId, saved.id);
    });

    testWidgets('back after Android closed the app: Add answers the want, and Home asks about it no more', (tester) async {
      phone(tester);
      final app = appFor();
      picker.lost = ReceiptPicked(picture(7));
      await tester.runAsync(app.openJournal);
      final want = await boots(tester, app);
      // What the sheet kept as the camera went out, then what main does.
      final draft = EntryDraft(
        type: EntryType.spent,
        amount: '1200.00',
        currency: 'THB',
        category: SpendCategory.shopping,
        note: 'Boots',
        wantId: want.id,
      );
      await tester.runAsync(() => app.journal.saveDraft(draft));
      final back = await tester.runAsync(() => restoreDraft(journal: app.journal, picker: picker));
      expect(back?.wantId, want.id);
      app.services.pendingDraft.value = back;
      await app.pump(tester);
      expect(find.byType(EntrySheet), findsOneWidget, reason: 'the sheet again');
      expect(noteText(tester), 'Boots');
      await settle(tester, byId('home-want'));
      expect(byId('home-want'), findsOneWidget, reason: 'Home, behind the sheet, still asks');
      await tester.tapId('add-submit');
      await settleStore(tester);
      await tester.pumpAndSettle();
      final saved = (await entries(tester, app)).single;
      expect((saved.amountMinor, saved.note), (120000, 'Boots'));
      expect(saved.photo, isNotNull, reason: "with the camera's photo");
      final answered = (await tester.runAsync(app.journal.wants))!.single;
      expect(answered.status, WantStatus.added);
      expect(answered.entryId, saved.id);
      expect(answered.decidedOn, '2026-10-02');
      tester.expectScreen('home-screen');
      expect(byId('home-want'), findsNothing, reason: 'answered: no second "Yes, add it"');
    });
  });
}
