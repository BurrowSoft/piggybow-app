import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/receipt_photos.dart';
import 'package:piggybow/journal/receipt_picker.dart';
import 'package:piggybow/repeat/repeat.dart';

import 'helpers.dart';
import 'helpers/receipt_fakes.dart';

/// A photo the sheet shows (decodable, so its thumbnail draws), each [n]
/// with its own bytes.
final _pictures = <int, Uint8List>{};
Uint8List picture(int n) => _pictures.putIfAbsent(n, () => receiptPicture(width: 300 + n));

void main() {
  late MemoryReceiptPhotos photos;
  late FakeReceiptPicker picker;

  Future<TestApp> open(WidgetTester tester, {Future<void> Function(TestApp app)? seed}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    photos = MemoryReceiptPhotos();
    picker = FakeReceiptPicker();
    final app = TestApp(photos: photos, receiptPicker: picker);
    await tester.runAsync(app.openJournal);
    if (seed != null) await tester.runAsync(() => seed(app));
    await app.pump(tester);
    await tester.tapId('tab-timeline');
    await tester.pumpAndSettle();
    return app;
  }

  Future<List<Entry>> entries(WidgetTester tester, TestApp app) async => (await tester.runAsync(app.journal.entries))!;

  Future<void> lunch(TestApp app, {bool withPhoto = false}) async {
    final e = await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 4500,
      currency: 'THB',
      localDate: '2026-09-28',
      category: SpendCategory.food,
      note: 'Lunch',
    );
    if (withPhoto) await app.journal.updateEntry(e.copyWith(photo: await app.journal.savePhoto(picture(1))));
  }

  Future<void> pickWith(WidgetTester tester, ReceiptPick answer, {String button = 'add-photo', String source = 'photo-take'}) async {
    picker.answers.add(answer);
    await tester.revealId(button);
    await tester.tapId(button);
    await tester.pumpAndSettle();
    await tester.tapId(source);
    await tester.pumpAndSettle();
  }

  Future<void> startAdd(WidgetTester tester) async {
    await tester.tapId('tl-empty-add');
    await tester.pumpAndSettle();
    await tester.enterId('add-amount', '45');
    await tester.tapId('add-cat-food');
    await tester.pumpAndSettle();
  }

  testWidgets('Add: Take a photo, then Add: the entry keeps that photo', (tester) async {
    final app = await open(tester);
    await startAdd(tester);
    expect(find.text('Add a receipt photo'), findsOneWidget);
    await pickWith(tester, ReceiptPicked(picture(7)));
    expect(picker.asked, [ReceiptSource.camera]);
    expect(byId('photo-thumb'), findsOneWidget);
    // What TalkBack reads for the thumbnail.
    final thumb = find.descendant(of: byId('photo-thumb'), matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.label != null));
    expect(tester.widget<Semantics>(thumb.first).properties.label, 'Receipt photo. Tap to view.');
    await tester.tapId('add-submit');
    await tester.pumpAndSettle();
    final saved = (await entries(tester, app)).single;
    expect(saved.photo, isNotNull);
    expect(photos.files.keys, [saved.photo]);
    expect(photos.files[saved.photo], picture(7));
  });

  testWidgets('the sheet closed without Add: the photo picked is discarded', (tester) async {
    final app = await open(tester);
    await startAdd(tester);
    await pickWith(tester, ReceiptPicked(picture(7)), source: 'photo-choose');
    expect(picker.asked, [ReceiptSource.gallery]);
    expect(photos.files, hasLength(1));
    await tester.tapId('add-back');
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    expect(await entries(tester, app), isEmpty);
    expect(photos.files, isEmpty);
  });

  testWidgets('Replace before Add: only the last photo is kept', (tester) async {
    final app = await open(tester);
    await startAdd(tester);
    await pickWith(tester, ReceiptPicked(picture(1)));
    await pickWith(tester, ReceiptPicked(picture(2)), button: 'photo-replace');
    await tester.tapId('add-submit');
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    final saved = (await entries(tester, app)).single;
    expect(photos.files.keys, [saved.photo]);
    expect(photos.files[saved.photo], picture(2));
  });

  testWidgets('Edit: Remove photo, then Save: the photo goes; nothing asked', (tester) async {
    final app = await open(tester, seed: (app) => lunch(app, withPhoto: true));
    await tester.tapId('tl-row-entry-1');
    await tester.pumpAndSettle();
    expect(byId('photo-thumb'), findsOneWidget);
    await tester.revealId('photo-remove');
    await tester.tapId('photo-remove');
    await tester.pumpAndSettle();
    expect(find.text('Add a receipt photo'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tapId('edit-save');
    await tester.pumpAndSettle();
    expect((await entries(tester, app)).single.photo, isNull);
    expect(photos.files, isEmpty);
  });

  testWidgets('Edit: Remove photo, then close without Save: the photo stays', (tester) async {
    final app = await open(tester, seed: (app) => lunch(app, withPhoto: true));
    final before = (await entries(tester, app)).single.photo;
    await tester.tapId('tl-row-entry-1');
    await tester.pumpAndSettle();
    await tester.revealId('photo-remove');
    await tester.tapId('photo-remove');
    await tester.pumpAndSettle();
    await tester.tapId('add-back');
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    expect((await entries(tester, app)).single.photo, before);
    expect(photos.files.keys, [before]);
  });

  testWidgets('the camera refused on iPhone, and a photo that fails, are said under the row', (tester) async {
    await open(tester);
    await startAdd(tester);
    await pickWith(tester, const ReceiptCameraDenied());
    expect(find.text("Piggybow can't use the camera. You can allow it in Settings."), findsOneWidget);
    await pickWith(tester, const ReceiptFailed(), source: 'photo-choose');
    expect(find.text("Couldn't add that photo. Try another one."), findsOneWidget);
    expect(photos.files, isEmpty);
  });

  testWidgets('the Timeline row marks an entry with a photo, and only that one', (tester) async {
    await open(
      tester,
      seed: (app) async {
        await lunch(app, withPhoto: true);
        await lunch(app);
      },
    );
    // The mark on the row with a photo (read out with the row), none on the other.
    for (final (id, marks) in [('tl-row-entry-1', 1), ('tl-row-entry-2', 0)]) {
      await tester.revealId(id);
      final mark = find.descendant(of: byId(id), matching: find.byIcon(Icons.receipt_long_outlined));
      expect(mark, findsNWidgets(marks), reason: id);
      if (marks == 1) expect(tester.widget<Icon>(mark).semanticLabel, 'Has a receipt photo');
    }
  });

  testWidgets('Add again never copies the photo: the copy has none, the original keeps its own', (tester) async {
    final app = await open(tester, seed: (app) => lunch(app, withPhoto: true));
    await tester.revealId('tl-row-entry-1');
    await tester.longPress(byId('tl-row-entry-1'));
    await tester.pumpAndSettle();
    await tester.tapId('tl-repeat');
    await tester.pumpAndSettle();
    final all = await entries(tester, app);
    expect(all, hasLength(2));
    final original = all.firstWhere((e) => e.id == 'entry-1');
    final copy = all.firstWhere((e) => e.id != 'entry-1');
    expect(original.photo, isNotNull);
    expect(copy.photo, isNull);
    expect(photos.files.keys, [original.photo]);
  });

  test("a repeat's next entries never carry the first one's photo", () async {
    final memory = MemoryReceiptPhotos();
    final app = TestApp(photos: memory);
    await app.openJournal();
    final id = await app.journal.savePhoto(jpeg(3));
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 900,
      currency: 'THB',
      localDate: '2026-09-01',
      category: SpendCategory.food,
      repeat: const RepeatSchedule.monthly(1),
      today: '2026-09-01',
      photo: id,
    );
    final added = await app.journal.catchUpRepeats(today: '2026-10-02');
    expect(added, isNotEmpty);
    expect(added.every((e) => e.photo == null), isTrue);
    expect((await app.journal.entries()).where((e) => e.photo != null), hasLength(1));
  });

  test('the store keeps only copies without metadata, and only ever v4 ids', () async {
    final memory = MemoryReceiptPhotos();
    final app = TestApp(photos: memory);
    await app.openJournal();
    final id = await app.journal.savePhoto(jpeg(4));
    expect(ReceiptPhotos.isId(id), isTrue);
    final withExif = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x04, 0x00, 0x00, 0xFF, 0xD9]);
    await expectLater(app.journal.savePhoto(withExif), throwsA(anything));
    expect(memory.files.keys, [id]);
    // Discarding a photo an entry names does nothing.
    final e = await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 100,
      currency: 'THB',
      localDate: '2026-10-02',
      category: SpendCategory.food,
      photo: id,
    );
    await app.journal.discardPhoto(id);
    expect(memory.files.keys, [id]);
    expect((await app.journal.entry(e.id))!.photo, id);
  });

  testWidgets("the second choice names the phone's own word: a gallery on "
      'Android, the library on an iPhone (F-IOS-GALLERY)', (tester) async {
    await open(tester);
    await startAdd(tester);
    await tester.revealId('add-photo');
    await tester.tapId('add-photo');
    await tester.pumpAndSettle();
    expect(byId('photo-choose'), findsOneWidget);
    final iPhone = Theme.of(tester.element(byId('photo-choose'))).platform == TargetPlatform.iOS;
    expect(
      find.descendant(of: byId('photo-choose'), matching: find.text(iPhone ? 'Choose from library' : 'Choose from gallery')),
      findsOneWidget,
    );
    expect(find.text(iPhone ? 'Choose from gallery' : 'Choose from library'), findsNothing);
  }, variant: TargetPlatformVariant(<TargetPlatform>{TargetPlatform.android, TargetPlatform.iOS}));
}
