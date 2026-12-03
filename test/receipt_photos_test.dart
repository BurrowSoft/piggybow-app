import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_snapshot.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/journal/receipt_photos.dart';
import 'package:piggybow/tips/tip_request.dart';
import 'package:sembast/sembast_memory.dart' show newDatabaseFactoryMemory;

import 'helpers.dart';

/// Feature 43, receipt photos: the app's copies, kept only in its own folder
/// and never in the phone's own backup; each deleted with its entry (only
/// once Undo is gone), when replaced or removed, with Delete all my data,
/// and on a restore; and swept at every start when no entry names one.
void main() {
  const a = '0f8fad5b-d9cb-469f-a165-70867728950e';
  const b = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
  const c = '16fd2706-8baf-433b-82eb-8c7fada847da';
  final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  late Directory root;
  late Directory folder;
  late List<String> calls;
  late ReceiptPhotos photos;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('receipt_photos_test');
    folder = Directory('${root.path}/${ReceiptPhotos.folderName}');
    calls = [];
    photos = ReceiptPhotos(
      folder,
      exclude: (path) async {
        // The mark comes before anything is written in the folder.
        calls.add('exclude ${folder.existsSync() && folder.listSync().isEmpty ? 'empty' : 'not empty'}');
      },
    );
  });

  tearDown(() async {
    if (root.existsSync()) await root.delete(recursive: true);
  });

  List<String> files() {
    if (!folder.existsSync()) return [];
    return [for (final f in folder.listSync()) f.uri.pathSegments.last]..sort();
  }

  group('the folder', () {
    test("is marked out of the phone's own backup before the first photo is written", () async {
      await photos.save(a, jpeg);
      expect(calls, ['exclude empty']);
      expect(files(), ['$a.jpg']);
      expect(await photos.read(a), jpeg);
    });

    test('and again at every start', () async {
      await photos.save(a, jpeg);
      await photos.prepare();
      expect(calls, hasLength(2));
    });

    test('is named the way the backup rules and iOS expect: inside the app, its own', () {
      expect(ReceiptPhotos.folderName, 'receipt_photos');
    });

    test('sits beside the journal file, in the folder the journal opens in', () async {
      final store = await JournalStore.openIn(root, clock: testClock);
      addTearDown(store.close);
      expect(Directory('${root.path}/${ReceiptPhotos.folderName}').existsSync(), isTrue);
      expect(ReceiptPhotos.inside(root).folder.path, folder.path);
    });

    test('a photo the mark failed for is never written', () async {
      final refusing = ReceiptPhotos(folder, exclude: (_) async => throw StateError('no'));
      await expectLater(refusing.save(a, jpeg), throwsStateError);
      expect(files(), isEmpty);
    });
  });

  group('the names', () {
    test('only a lowercase v4 uuid is a photo id: never a path', () async {
      expect(ReceiptPhotos.isId(a), isTrue);
      for (final bad in [
        a.toUpperCase(),
        '../$a',
        '$a/../x',
        '$a.jpg',
        '',
        '00000000-0000-0000-0000-000000000000',
        null,
        42,
      ]) {
        expect(ReceiptPhotos.isId(bad), isFalse, reason: '$bad');
      }
      await expectLater(photos.save('../x', jpeg), throwsArgumentError);
      await expectLater(photos.delete('../x'), throwsArgumentError);
      await expectLater(photos.read('../x'), throwsArgumentError);
    });
  });

  group('deleting', () {
    test('one photo; one that is not there is fine', () async {
      await photos.save(a, jpeg);
      await photos.save(b, jpeg);
      await photos.delete(a);
      await photos.delete(c);
      expect(files(), ['$b.jpg']);
      expect(await photos.read(a), isNull);
    });

    test('keepOnly: every file no id names goes, a half-written one too', () async {
      await photos.save(a, jpeg);
      await photos.save(b, jpeg);
      File('${folder.path}/$c.jpg.part').writeAsBytesSync(jpeg);
      File('${folder.path}/stray.txt').writeAsStringSync('x');
      Directory('${folder.path}/sub').createSync();
      await photos.keepOnly({b, c});
      expect(files(), ['$b.jpg']);
    });

    test('wipe: the folder and everything in it', () async {
      await photos.save(a, jpeg);
      await photos.wipe();
      expect(folder.existsSync(), isFalse);
      // Nothing to wipe is fine too.
      await photos.wipe();
    });
  });

  group('the entry', () {
    Map<String, Object?> record({Object? photo}) => {
      'type': 'spent',
      'amount_minor': 100,
      'currency': 'THB',
      'category': 'food',
      'note': '',
      'local_date': '2026-12-01',
      'created_at': '2026-12-01T02:00:00.000Z',
      'updated_at': '2026-12-01T02:00:00.000Z',
      'photo': ?photo,
    };

    test('carries its photo id, and a record without one is as before', () {
      final e = Entry.fromMap('e1', record(photo: a))!;
      expect(e.photo, a);
      expect(e.toMap()['photo'], a);
      final none = Entry.fromMap('e1', record())!;
      expect(none.photo, isNull);
      expect(none.toMap().containsKey('photo'), isFalse);
    });

    test('a photo value that is not an id is read as no photo, never as a path', () {
      for (final bad in ['../x', a.toUpperCase(), 7]) {
        expect(Entry.fromMap('e1', record(photo: bad))!.photo, isNull, reason: '$bad');
      }
    });

    test('copyWith sets and clears it; equality sees it', () {
      final e = Entry.fromMap('e1', record())!;
      final withPhoto = e.copyWith(photo: a);
      expect(withPhoto.photo, a);
      expect(withPhoto == e, isFalse);
      expect(withPhoto.copyWith(clearPhoto: true).photo, isNull);
      expect(withPhoto.copyWith(note: 'x').photo, a);
    });
  });

  group('the journal', () {
    late MovableClock clock;
    late JournalStore store;
    var ids = 0;

    setUp(() async {
      ids = 0;
      clock = MovableClock(DateTime.utc(2026, 12, 1, 2, 0));
      store = await JournalStore.inMemory(clock: clock, newId: () => 'e${++ids}', photos: photos);
    });

    tearDown(() => store.close());

    Future<Entry> spend({String? photo}) async {
      final e = await store.addEntry(
        type: EntryType.spent,
        amountMinor: 100,
        currency: 'THB',
        localDate: '2026-12-01',
        category: SpendCategory.food,
      );
      if (photo == null) return e;
      await photos.save(photo, jpeg);
      return store.updateEntry(e.copyWith(photo: photo));
    }

    test('an edit keeps the photo; replacing it deletes the old file', () async {
      final e = await spend(photo: a);
      expect((await store.entry(e.id))!.photo, a);
      await store.updateEntry(e.copyWith(note: 'lunch'));
      expect(files(), ['$a.jpg']);
      await photos.save(b, jpeg);
      await store.updateEntry(e.copyWith(photo: b));
      expect((await store.entry(e.id))!.photo, b);
      expect(files(), ['$b.jpg']);
    });

    test('removing it deletes the file', () async {
      final e = await spend(photo: a);
      await store.updateEntry(e.copyWith(clearPhoto: true));
      expect((await store.entry(e.id))!.photo, isNull);
      expect(files(), isEmpty);
    });

    test('a delete keeps the file while Undo can put it back; Undo brings back both', () async {
      final e = await spend(photo: a);
      await store.deleteEntry(e.id);
      expect(files(), ['$a.jpg']);
      final back = await store.restoreEntry(e.id);
      expect(back.photo, a);
      expect(files(), ['$a.jpg']);
      // Undo used: the message closing afterwards deletes nothing.
      await store.forgetDeleted(e.id);
      expect(files(), ['$a.jpg']);
    });

    test('once Undo is gone, the deleted entry\'s photo goes', () async {
      final e = await spend(photo: a);
      final other = await spend(photo: b);
      await store.deleteEntry(e.id);
      await store.forgetDeleted(e.id);
      expect(files(), ['$b.jpg']);
      expect((await store.entry(other.id))!.photo, b);
    });

    test('Delete all my data deletes every photo', () async {
      await spend(photo: a);
      await spend(photo: b);
      await store.wipe();
      expect(folder.existsSync(), isFalse);
    });

    test('a snapshot names the photo but holds none: the backup file adds them '
        '(photosForBackup, backup_photos_test)', () async {
      await spend(photo: a);
      final snapshot = await store.snapshot();
      expect(snapshot.entries.values.single['photo'], a);
      expect(snapshot.photos, isEmpty);
    });

    test('a restore replaces the folder: no photo of the old journal stays', () async {
      final e = await spend(photo: a);
      await spend(photo: b);
      final snapshot = await store.snapshot();
      await store.deleteEntry(e.id);
      await store.replaceWith(snapshot);
      expect(files(), isEmpty);
      expect([for (final x in await store.entries()) x.photo], [null, null]);
      // The old journal's Undo is gone with it: nothing comes back.
      await store.forgetDeleted(e.id);
      expect(files(), isEmpty);
    });

    test('a record that names a photo from a backup is restored without it', () async {
      await spend();
      final snapshot = await store.snapshot();
      final entries = {
        for (final MapEntry(:key, :value) in snapshot.entries.entries) key: {...value, 'photo': c},
      };
      await store.replaceWith(
        JournalSnapshot(
          entries: entries,
          goals: snapshot.goals,
          categories: snapshot.categories,
          repeats: snapshot.repeats,
          settings: snapshot.settings,
        ),
      );
      expect((await store.entries()).single.photo, isNull);
    });

    test('at every start, a photo no entry names is swept', () async {
      final factory = newDatabaseFactoryMemory();
      final first = await JournalStore.inMemory(clock: clock, factory: factory, photos: photos, newId: () => 'k${++ids}');
      final kept = await first.addEntry(
        type: EntryType.spent,
        amountMinor: 100,
        currency: 'THB',
        localDate: '2026-12-01',
        category: SpendCategory.food,
      );
      await photos.save(a, jpeg);
      await first.updateEntry(kept.copyWith(photo: a));
      // A photo saved for an entry that was never written, and one whose
      // entry was deleted just before the app was closed (Undo lasts only
      // as long as the app is open).
      await photos.save(b, jpeg);
      final gone = await first.addEntry(
        type: EntryType.spent,
        amountMinor: 200,
        currency: 'THB',
        localDate: '2026-12-01',
        category: SpendCategory.food,
      );
      await photos.save(c, jpeg);
      await first.updateEntry(gone.copyWith(photo: c));
      await first.deleteEntry(gone.id);
      await first.close();
      calls.clear();
      final second = await JournalStore.inMemory(clock: clock, factory: factory, photos: photos);
      expect(files(), ['$a.jpg']);
      expect(calls, hasLength(1), reason: 'marked out of the backup again');
      await second.close();
    });
  });

  group('never leaving the phone', () {
    test('the tip request holds no photo id', () {
      final e = Entry.fromMap('e1', {
        'type': 'spent',
        'amount_minor': 100,
        'currency': 'THB',
        'category': 'food',
        'note': '',
        'local_date': '2026-12-01',
        'created_at': '2026-12-01T02:00:00.000Z',
        'updated_at': '2026-12-01T02:00:00.000Z',
        'photo': a,
      })!;
      final request = buildTipRequest(
        language: 'en',
        todayWire: '2026-12-01',
        entries: [e],
        planMinor: null,
        goalPercent: null,
        activeGoals: 0,
        picks: const {},
      );
      expect(jsonEncode(request.toJson()), isNot(contains(a)));
    });

    test('only the journal, the photo store, the entry, its sheet, the sheet\'s draft and its '
        'Timeline row name a photo: never the tips, the suggestions, the CSV or a share', () {
      final reads = RegExp(r'\.photo\b|receipt_photos|ReceiptPhotos');
      final allowed = {
        'lib/journal/entry.dart',
        'lib/journal/journal_store.dart',
        'lib/journal/receipt_photos.dart',
        // The sheet's draft while a pick is out: beside the journal, on the
        // phone only, out of its backup (entry_draft_test).
        'lib/journal/entry_draft.dart',
        // The sheet that adds, shows and removes it, and the Timeline row's
        // mark: on the phone, never sent.
        'lib/features/add/entry_sheet.dart',
        'lib/features/timeline/timeline_screen.dart',
      };
      final found = <String>{
        for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') && reads.hasMatch(f.readAsStringSync())) f.path.replaceAll(r'\', '/'),
      };
      expect(found, allowed);
    });
  });
}
