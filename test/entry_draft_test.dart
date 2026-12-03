import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/features/me/me_actions.dart' show journalCsv;
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/entry_draft.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/money/rate.dart';
import 'package:piggybow/tips/tip_request.dart' show tipRequestFor;
import 'package:sembast/sembast.dart' show DatabaseFactory;
import 'package:sembast/sembast_memory.dart' show newDatabaseFactoryMemory;

import 'helpers.dart';
import 'helpers/receipt_fakes.dart';

/// Feature 43's draft (EntryDraft): the entry sheet as a photo pick left
/// it, kept beside the journal while the camera is out, so that what was
/// typed comes back when Android closes the app meanwhile. Never in the
/// journal, so never in a backup file, the CSV or a tip request; out of
/// the phone's own backup; gone with Delete all my data, with a restore,
/// and after a day.
void main() {
  late MemoryReceiptPhotos photos;
  late MemoryDraftFile drafts;
  late MovableClock clock;
  late DatabaseFactory factory;

  setUp(() {
    photos = MemoryReceiptPhotos();
    drafts = MemoryDraftFile();
    clock = MovableClock(DateTime.utc(2026, 10, 2, 1, 30));
    factory = newDatabaseFactoryMemory();
  });

  /// The journal, opened as at a start: the same one each time.
  Future<JournalStore> start() =>
      JournalStore.inMemory(clock: clock, factory: factory, photos: photos, drafts: drafts);

  const draft = EntryDraft(
    type: EntryType.spent,
    amount: '1234,5',
    currency: 'EUR',
    rate: '39,12',
    direction: RateDirection.fromHome,
    category: SpendCategory.food,
    feeling: Feeling.worthIt,
    note: 'Market, with the receipt',
    date: '2026-09-28',
    goalId: 'goal-1',
    repeat: 'monthly',
  );

  test('a draft is kept as the sheet stood, and read back whole', () async {
    final journal = await start();
    await journal.saveDraft(draft);
    expect(drafts.text, isNotNull, reason: 'kept');
    expect((await journal.pendingDraft())?.toJson(), draft.toJson());
    await journal.dropDraft();
    expect(drafts.text, isNull);
    expect(await journal.pendingDraft(), isNull);
    await journal.close();
  });

  test('the amount and the rate are kept as typed, never as numbers', () async {
    final journal = await start();
    await journal.saveDraft(draft);
    expect(drafts.text, isNotNull, reason: 'kept');
    final stored = jsonDecode(drafts.text!) as Map<String, Object?>;
    expect(stored['amount'], '1234,5');
    expect(stored['rate'], '39,12');
    expect(stored.values.whereType<num>(), isEmpty, reason: 'no number in a draft');
    await journal.close();
  });

  test('within the day, a start keeps the photos the draft names and sweeps the other unnamed ones', () async {
    final first = await start();
    final picked = await first.savePhoto(jpeg(1));
    final chosen = await first.savePhoto(jpeg(2));
    // Saved for an entry that was never written, and no draft names it.
    await first.savePhoto(jpeg(3));
    await first.saveDraft(draft.withPhoto(picked).withPhoto(chosen));
    await first.close();
    clock.now = clock.now.add(const Duration(hours: 23));
    final second = await start();
    expect(photos.files.keys.toSet(), {picked, chosen});
    final back = await second.pendingDraft();
    expect(back?.photo, chosen);
    expect(back?.picked, {picked, chosen});
    await second.close();
  });

  test('a day later the draft is gone, and its photos go with that start', () async {
    final first = await start();
    final picked = await first.savePhoto(jpeg(1));
    await first.saveDraft(draft.withPhoto(picked));
    expect(drafts.text, isNotNull, reason: 'kept');
    await first.close();
    clock.now = clock.now.add(const Duration(hours: 25));
    final second = await start();
    expect(drafts.text, isNull);
    expect(photos.files, isEmpty);
    expect(await second.pendingDraft(), isNull);
    await second.close();
  });

  test('an unreadable draft is deleted, never half used', () async {
    final journal = await start();
    final saved = clock.now.toIso8601String();
    for (final text in [
      '{',
      '[]',
      '{"saved_at": "$saved", "type": "lent"}',
      '{"saved_at": "$saved", "type": "spent", "photo": "../journal.db"}',
      '{"saved_at": "$saved", "type": "spent", "picked": ["receipt.jpg"]}',
      '{"saved_at": "$saved", "type": "spent", "amount": 12.5}',
      '{"saved_at": "$saved", "type": "spent", "date": "28/09/2026"}',
      '{"saved_at": "$saved", "type": "spent", "currency": "euro"}',
      '{"type": "spent"}',
    ]) {
      drafts.text = text;
      expect(await journal.pendingDraft(), isNull, reason: text);
      expect(drafts.text, isNull, reason: '$text: deleted');
    }
    drafts.text = jsonEncode({'saved_at': saved, ...draft.toJson()});
    expect((await journal.pendingDraft())?.toJson(), draft.toJson(), reason: 'a whole one reads');
    await journal.close();
  });

  test('the want a "Yes, add it" sheet answers is kept with it, through a recovered photo and a start; '
      'a draft kept before there was one reads without', () async {
    const boots = EntryDraft(type: EntryType.spent, amount: '1200.00', note: 'Boots', wantId: 'want-boots');
    final first = await start();
    final photo = await first.savePhoto(jpeg(1));
    await first.saveDraft(boots.tried().withPhoto(photo));
    expect(drafts.text, isNotNull, reason: 'kept');
    expect((jsonDecode(drafts.text!) as Map<String, Object?>)['want'], 'want-boots');
    await first.close();
    final second = await start();
    final back = await second.pendingDraft();
    expect(back?.wantId, 'want-boots');
    expect(back?.photo, photo);
    expect(back?.note, 'Boots');

    // An older draft has no "want": it reads, answering no want.
    final saved = clock.now.toIso8601String();
    final older = {'saved_at': saved, ...draft.toJson()}..remove('want');
    drafts.text = jsonEncode(older);
    final read = await second.pendingDraft();
    expect(read?.note, draft.note);
    expect(read?.wantId, isNull);
    // One that isn't text is off, like any field of the wrong type.
    drafts.text = jsonEncode({...older, 'want': 7});
    expect(await second.pendingDraft(), isNull);
    expect(drafts.text, isNull, reason: 'deleted');
    await second.close();
  });

  test('Delete all my data deletes the draft', () async {
    final journal = await start();
    await journal.saveDraft(draft);
    expect(drafts.text, isNotNull, reason: 'kept');
    await journal.wipe();
    expect(drafts.text, isNull);
    await journal.close();
  });

  test('a restore from a backup file deletes the draft, and the photos it kept go', () async {
    final journal = await start();
    final picked = await journal.savePhoto(jpeg(1));
    await journal.saveDraft(draft.withPhoto(picked));
    expect(drafts.text, isNotNull, reason: 'kept');
    await journal.replaceWith(await journal.snapshot());
    expect(drafts.text, isNull);
    expect(photos.files, isEmpty);
    await journal.close();
  });

  test('the backup file, the CSV and a tip request never carry a draft', () async {
    final app = TestApp(photos: photos, drafts: drafts);
    await app.openJournal();
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 4500,
      currency: 'THB',
      localDate: '2026-10-01',
      category: SpendCategory.food,
      note: 'Lunch',
    );
    Future<String> everything() async {
      final s = await app.journal.snapshot();
      return [
        jsonEncode([s.entries, s.goals, s.categories, s.repeats, s.settings]),
        await journalCsv(app.services),
        jsonEncode((await tipRequestFor(app.journal, app.localDay.todayWire)).toJson()),
      ].join('\n');
    }

    final before = await everything();
    await app.journal.saveDraft(
      const EntryDraft(
        type: EntryType.spent,
        amount: '99',
        category: SpendCategory.transport,
        feeling: Feeling.notReally,
        note: 'Taxi to the airport',
        date: '2026-10-02',
      ),
    );
    expect(drafts.text, isNotNull, reason: 'kept');
    final after = await everything();
    expect(after, before);
    expect(after, isNot(contains('Taxi to the airport')));
    await app.journal.close();
  });

  test("the draft's file is beside the journal, and the phone's own backup leaves it out", () {
    final support = Directory('${Directory.systemTemp.path}/support');
    expect(DraftFile.inside(support).file.path, '${support.path}/${DraftFile.fileName}');
    expect(DraftFile.fileName, isNot(JournalStore.fileName));
    // Android names only the journal and the settings (backup_rules_test);
    // an iPhone keeps the whole folder out (JournalStore.openIn).
    for (final path in [
      'android/app/src/main/res/xml/data_extraction_rules.xml',
      'android/app/src/main/res/xml-v28/backup_rules.xml',
    ]) {
      final xml = File(path).readAsStringSync();
      expect(xml, isNot(contains('entry_draft')), reason: path);
      final included = {for (final m in RegExp(r'<include\b[^>]*path="([^"]*)"').allMatches(xml)) m[1]};
      expect(included, {JournalStore.fileName, 'FlutterSharedPreferences.xml'}, reason: path);
    }
  });

  test('the file is written whole or not at all, and a half-written one is never read', () async {
    final dir = await Directory.systemTemp.createTemp('entry_draft_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = DraftFile.inside(dir);
    await file.write('{"a": 1}');
    expect(await file.read(), '{"a": 1}');
    expect([for (final e in dir.listSync()) e.uri.pathSegments.last], [DraftFile.fileName], reason: 'nothing beside it');
    // A start after the app was closed mid-write: only the part was written.
    File('${dir.path}/${DraftFile.fileName}.part').writeAsStringSync('{"a"');
    expect(await file.read(), '{"a": 1}', reason: 'the whole one');
    await file.delete();
    expect(dir.listSync(), isEmpty, reason: 'the part goes too');
    expect(await file.read(), isNull);
  });
}
