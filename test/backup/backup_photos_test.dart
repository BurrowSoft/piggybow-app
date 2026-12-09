import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_file.dart';
import 'package:piggybow/backup/backup_flow.dart';
import 'package:piggybow/backup/backup_snapshot.dart';
import 'package:piggybow/data/models.dart' show ReminderTime;
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/journal/receipt_photos.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import '../helpers.dart';
import '../helpers/receipt_fakes.dart';

/// Feature 43, receipt photos in the backup file (schema 4): the photos go
/// in newest first, by their entry's day, up to 25 MiB of JPEG; the rest are
/// counted, and their entries carry no photo. A restore writes the file's
/// photos first, then the journal, then keeps only the photos it names, so
/// a failure anywhere leaves the journal and its photos as they were.
void main() {
  const a = '0f8fad5b-d9cb-469f-a165-70867728950e';
  const b = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
  const c = '16fd2706-8baf-433b-82eb-8c7fada847da';
  const d = '6ba7b810-9dad-41d1-80b4-00c04fd430c8';
  const prefs = PrefsSnapshot(
    localeCode: null,
    appearance: null,
    palette: null,
    reminderTime: ReminderTime(21, 0),
    reminderWasOn: false,
  );
  const fast = BackupKdf(memoryKiB: 64, iterations: 1, parallelism: 1);

  /// A backup made of [journal] and its [photos] (JournalStore.photosForBackup),
  /// as a restore reads it: through the file's JSON, each photo read from its
  /// file then.
  JournalSnapshot restored(JournalSnapshot journal, Map<String, BackupJpeg> photos) =>
      BackupSnapshot.fromJson(
        jsonDecode(
          jsonEncode(BackupSnapshot(journal: journal, photoFiles: photos, prefs: prefs).toJson()),
        ),
      ).journal;

  /// A JPEG with no metadata, [size] bytes long: its start and its end,
  /// then [fill] the segment reader never reaches.
  Uint8List jpegOf(int size, [int fill = 0]) {
    final bytes = Uint8List(size)..fillRange(0, size, fill);
    bytes.setAll(0, const [0xFF, 0xD8, 0xFF, 0xD9]);
    return bytes;
  }

  late Directory root;
  late Directory folder;
  late ReceiptPhotos photos;
  late MovableClock clock;
  late JournalStore store;
  var ids = 0;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('backup_photos_test');
    folder = Directory('${root.path}/${ReceiptPhotos.folderName}');
    photos = ReceiptPhotos(folder, exclude: (_) async {});
    ids = 0;
    clock = MovableClock(DateTime.utc(2026, 12, 1, 2, 0));
    store = await JournalStore.inMemory(clock: clock, newId: () => 'e${++ids}', photos: photos);
  });

  tearDown(() async {
    await store.close();
    if (root.existsSync()) await root.delete(recursive: true);
  });

  List<String> files() {
    if (!folder.existsSync()) return [];
    return [for (final f in folder.listSync()) f.uri.pathSegments.last]..sort();
  }

  /// A spend on [day], with photo [photo] of [size] bytes when given.
  Future<Entry> spend(String day, {String? photo, int size = 4, int fill = 0}) async {
    final e = await store.addEntry(
      type: EntryType.spent,
      amountMinor: 100,
      currency: 'THB',
      localDate: day,
      category: SpendCategory.food,
    );
    if (photo == null) return e;
    await photos.save(photo, jpegOf(size, fill));
    return store.updateEntry(e.copyWith(photo: photo));
  }

  Map<String, Object?> entryOf(JournalSnapshot s, String entryId) => s.entries[entryId]!;

  group('backing up', () {
    test('photos came with schema 4, with its step from 3; the photos\' share is 25 MiB of the 50 MB file', () {
      expect(backupSchema, greaterThanOrEqualTo(4));
      expect(backupMigrations.keys, containsAll([1, 2, 3]));
      expect(backupPhotosMaxBytes, 25 * 1024 * 1024);
      expect(backupMaxBytes, 50 * 1024 * 1024);
    });

    test('newest first, by the entry\'s day, up to the cap; the rest counted, '
        'and their entries carry no photo', () async {
      final oldest = await spend('2026-11-01', photo: a, size: 10);
      final newest = await spend('2026-11-20', photo: b, size: 10);
      final middle = await spend('2026-11-10', photo: c, size: 10);
      final none = await spend('2026-11-25');
      final made = await store.photosForBackup(await store.snapshot(), maxBytes: 25);
      expect(made.photos.keys, [b, c]);
      expect(made.leftOut, 1);
      expect(entryOf(made.journal, newest.id)['photo'], b);
      expect(entryOf(made.journal, middle.id)['photo'], c);
      expect(entryOf(made.journal, oldest.id).containsKey('photo'), isFalse);
      expect(entryOf(made.journal, none.id).containsKey('photo'), isFalse);
      expect(made.photos[b]!.read(), jpegOf(10));
      expect(made.journal.photos, isEmpty, reason: 'its files, not its bytes');
      // Nothing on the phone changed: the entry left out keeps its photo here.
      expect((await store.entry(oldest.id))!.photo, a);
      expect(files(), ['$a.jpg', '$b.jpg', '$c.jpg']..sort());
    });

    test('strictly newest first: once one doesn\'t fit, every older one stays out, '
        'even a smaller one', () async {
      await spend('2026-11-20', photo: a, size: 10);
      await spend('2026-11-10', photo: b, size: 20);
      await spend('2026-11-01', photo: c, size: 4);
      final made = await store.photosForBackup(await store.snapshot(), maxBytes: 25);
      expect(made.photos.keys, [a]);
      expect(made.leftOut, 2);
    });

    test('on the same day, the entry written later goes first', () async {
      await spend('2026-11-20', photo: a, size: 10);
      clock.now = clock.now.add(const Duration(minutes: 5));
      await spend('2026-11-20', photo: b, size: 10);
      final made = await store.photosForBackup(await store.snapshot(), maxBytes: 15);
      expect(made.photos.keys, [b]);
      expect(made.leftOut, 1);
    });

    test('the real cap: photos filling 25 MiB exactly all go; the next one is left out', () async {
      await spend('2026-11-20', photo: a, size: backupPhotosMaxBytes - 4);
      await spend('2026-11-10', photo: b, size: 4);
      await spend('2026-11-01', photo: c, size: 4);
      final made = await store.photosForBackup(await store.snapshot());
      expect(made.photos.keys, [a, b]);
      expect(made.leftOut, 1);
    });

    test('a photo whose file is gone is neither carried nor counted; its entry carries none', () async {
      final e = await spend('2026-11-20', photo: a);
      File('${folder.path}/$a.jpg').deleteSync();
      final made = await store.photosForBackup(await store.snapshot());
      expect(made.photos, isEmpty);
      expect(made.leftOut, 0);
      expect(entryOf(made.journal, e.id).containsKey('photo'), isFalse);
    });

    test('in the file: each photo as its id and its JPEG in base64, newest first; read back the same', () async {
      await spend('2026-11-01', photo: a, size: 6, fill: 1);
      await spend('2026-11-20', photo: b, size: 8, fill: 2);
      final made = await store.photosForBackup(await store.snapshot());
      final json =
          jsonDecode(jsonEncode(BackupSnapshot(journal: made.journal, photoFiles: made.photos, prefs: prefs).toJson()))
              as Map<String, Object?>;
      expect(json['schema'], backupSchemaPlain, reason: 'no repeat in your own category');
      expect((json['journal']! as Map<String, Object?>)['photos'], [
        {'id': b, 'jpeg': base64.encode(jpegOf(8, 2))},
        {'id': a, 'jpeg': base64.encode(jpegOf(6, 1))},
      ]);
      final back = BackupSnapshot.fromJson(json).journal;
      expect(back.photos.keys, [b, a]);
      expect(back.photos[b], jpegOf(8, 2));
      expect(back.photos[a], jpegOf(6, 1));
    });

    testWidgets('backUpToFile seals the photos in and says how many were left out', (tester) async {
      final app = TestApp(photos: MemoryReceiptPhotos());
      await tester.runAsync(app.openJournal);
      Future<void> add(String day, String id) async {
        final e = await app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 100,
          currency: 'THB',
          localDate: day,
          category: SpendCategory.food,
        );
        await app.photos!.save(id, jpegOf(8));
        await app.journal.updateEntry(e.copyWith(photo: id));
      }

      await tester.runAsync(() => add('2026-09-30', a));
      await tester.runAsync(() => add('2026-09-29', b));
      await app.pump(tester);
      final cache = Directory.systemTemp.createTempSync('pb_backup');
      addTearDown(() => cache.deleteSync(recursive: true));
      Object? sealed;
      final made = (await tester.runAsync(
        () => backUpToFile(
          app.services,
          app.session,
          'correct horse',
          hooks: BackupHooks(
            seal: (data, password, path) async {
              // Each photo as the file has it: read from its file, in base64.
              sealed = jsonDecode(jsonEncode(data));
            },
            cache: () async => cache,
            share: (XFile file) async => true,
            photosMaxBytes: 10,
          ),
        ),
      ))!;
      expect(made.shared, isTrue);
      expect(made.photosLeftOut, 1);
      final journal = (sealed! as Map<String, Object?>)['journal']! as Map<String, Object?>;
      expect(journal['photos'], [
        {'id': a, 'jpeg': base64.encode(jpegOf(8))},
      ]);
    });

    testWidgets('backUpToFile keeps the wait list: a want is back after a restore', (tester) async {
      final app = TestApp(photos: MemoryReceiptPhotos());
      await tester.runAsync(app.openJournal);
      final boots = (await tester.runAsync(
        () => app.journal.addWant(
          name: 'Boots',
          amountMinor: 120000,
          currency: 'THB',
          waitDays: 1,
          today: '2026-10-02',
        ),
      ))!;
      await app.pump(tester);
      final cache = Directory.systemTemp.createTempSync('pb_backup');
      addTearDown(() => cache.deleteSync(recursive: true));
      Object? sealed;
      await tester.runAsync(
        () => backUpToFile(
          app.services,
          app.session,
          'correct horse',
          hooks: BackupHooks(
            seal: (data, password, path) async {
              sealed = jsonDecode(jsonEncode(data));
            },
            cache: () async => cache,
            share: (XFile file) async => true,
          ),
        ),
      );
      final back = BackupSnapshot.fromJson(sealed! as Map<String, Object?>);
      final target = (await tester.runAsync(() => JournalStore.inMemory(clock: clock)))!;
      addTearDown(target.close);
      await tester.runAsync(() => target.replaceWith(back.journal));
      expect(await tester.runAsync(target.wants), [boots]);
    });
  });

  group('reading a file', () {
    Map<String, Object?> fileJson(
      JournalSnapshot journal, [
      Map<String, BackupJpeg> photos = const {},
    ]) =>
        jsonDecode(
              jsonEncode(BackupSnapshot(journal: journal, photoFiles: photos, prefs: prefs).toJson()),
            )
            as Map<String, Object?>;

    test('a schema 3 file, from before receipt photos, still opens and restores', () async {
      await spend('2026-11-20');
      final three = fileJson(await store.snapshot());
      three['schema'] = 3;
      (three['journal']! as Map<String, Object?>)
        ..remove('photos')
        ..remove('wants');
      final back = BackupSnapshot.fromJson(three).journal;
      expect(back.photos, isEmpty);
      final target = await JournalStore.inMemory(clock: clock);
      addTearDown(target.close);
      await target.replaceWith(back);
      expect(await target.entries(), hasLength(1));
    });

    test('a photos part this build can\'t read: not a backup', () async {
      await spend('2026-11-20', photo: a);
      final made = await store.photosForBackup(await store.snapshot());
      final good = fileJson(made.journal, made.photos);
      Map<String, Object?> edited(void Function(Map<String, Object?> journal) change) {
        final m = jsonDecode(jsonEncode(good)) as Map<String, Object?>;
        change(m['journal']! as Map<String, Object?>);
        return m;
      }

      final jpeg = base64.encode(jpegOf(4));
      final bad = {
        'no photos part': edited((j) => j.remove('photos')),
        'photos not a list': edited((j) => j['photos'] = {a: jpeg}),
        'a photo not a map': edited((j) => j['photos'] = [jpeg]),
        'an id not text': edited((j) => j['photos'] = [{'id': 7, 'jpeg': jpeg}]),
        'a JPEG not text': edited((j) => j['photos'] = [{'id': a, 'jpeg': 7}]),
        'a JPEG not base64': edited((j) => j['photos'] = [{'id': a, 'jpeg': '%%%'}]),
        'the same id twice': edited((j) => j['photos'] = [
          {'id': a, 'jpeg': jpeg},
          {'id': a, 'jpeg': jpeg},
        ]),
      };
      for (final MapEntry(:key, :value) in bad.entries) {
        expect(() => BackupSnapshot.fromJson(value), throwsA(isA<NotABackup>()), reason: key);
        // The same once the opening isolate has turned what it could into
        // bytes: what it can't read it leaves for fromJson to refuse.
        expect(
          () => BackupSnapshot.fromJson(decodeBackupPhotos(jsonDecode(jsonEncode(value)))),
          throwsA(isA<NotABackup>()),
          reason: '$key, decoded first',
        );
      }
      expect(BackupSnapshot.fromJson(good).journal.photos.keys, [a]);
    });

    test("decoded in the opening isolate: each photo's base64 becomes its bytes, "
        'in place, and the file reads the same either way', () async {
      await spend('2026-11-01', photo: a, size: 6, fill: 1);
      await spend('2026-11-20', photo: b, size: 8, fill: 2);
      final made = await store.photosForBackup(await store.snapshot());
      final text = fileJson(made.journal, made.photos);
      final decoded = decodeBackupPhotos(jsonDecode(jsonEncode(text)))! as Map<String, Object?>;
      final photos = (decoded['journal']! as Map<String, Object?>)['photos']! as List<Object?>;
      expect([for (final p in photos) (p! as Map<String, Object?>)['jpeg']], [jpegOf(8, 2), jpegOf(6, 1)]);
      expect([for (final p in photos) (p! as Map<String, Object?>)['jpeg']], everyElement(isA<Uint8List>()));
      final viaBytes = BackupSnapshot.fromJson(decoded).journal.photos;
      final viaText = BackupSnapshot.fromJson(text).journal.photos;
      expect(viaBytes.keys, [b, a]);
      expect(viaBytes, viaText);
      // Anything that isn't a backup's JSON passes through untouched.
      expect(decodeBackupPhotos('not a map'), 'not a map');
      expect(decodeBackupPhotos({'journal': 7}), {'journal': 7});
    });

    test('checked before anything is touched: a photo with metadata, not a JPEG, '
        'or not named by a photo id refuses the file', () async {
      final e = await spend('2026-11-20', photo: a);
      final made = (await store.photosForBackup(await store.snapshot())).journal;
      JournalSnapshot withPhotos(Map<String, Uint8List> photos) => JournalSnapshot(
        entries: made.entries,
        goals: made.goals,
        categories: made.categories,
        repeats: made.repeats,
        settings: made.settings,
        photos: photos,
      );
      // An APP1 (EXIF) segment, then the end of the image.
      final exif = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x04, 0x45, 0x78, 0xFF, 0xD9]);
      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      for (final MapEntry(:key, :value) in {
        'metadata': {a: exif},
        'not a JPEG': {a: png},
        'not a photo id': {'../$a': jpegOf(4)},
        'an id in capitals': {a.toUpperCase(): jpegOf(4)},
      }.entries) {
        expect(() => JournalStore.checkSnapshot(withPhotos(value)), throwsFormatException, reason: key);
      }
      final checked = JournalStore.checkSnapshot(withPhotos({a: jpegOf(4)}));
      expect(checked.photos.keys, [a]);
      expect(checked.entries[e.id]!['photo'], a);
    });

    test('a photo no entry names isn\'t restored; an entry whose photo the file '
        'doesn\'t hold is restored without one', () async {
      final e = await spend('2026-11-20', photo: a);
      final made = (await store.photosForBackup(await store.snapshot())).journal;
      final checked = JournalStore.checkSnapshot(
        JournalSnapshot(
          entries: made.entries,
          goals: made.goals,
          categories: made.categories,
          repeats: made.repeats,
          settings: made.settings,
          photos: {b: jpegOf(4)},
        ),
      );
      expect(checked.photos, isEmpty);
      expect(checked.entries[e.id]!.containsKey('photo'), isFalse);
    });
  });

  group('a restore', () {
    late Directory otherRoot;

    /// A backup from another phone: two spends with photos c and d.
    Future<JournalSnapshot> fromAnotherPhone() async {
      otherRoot = await Directory.systemTemp.createTemp('backup_photos_other');
      addTearDown(() => otherRoot.delete(recursive: true));
      final otherPhotos = ReceiptPhotos(Directory('${otherRoot.path}/p'), exclude: (_) async {});
      var n = 0;
      final other = await JournalStore.inMemory(clock: clock, newId: () => 'o${++n}', photos: otherPhotos);
      for (final (day, id, fill) in [('2026-10-01', c, 3), ('2026-10-02', d, 4)]) {
        final e = await other.addEntry(
          type: EntryType.spent,
          amountMinor: 500,
          currency: 'THB',
          localDate: day,
          category: SpendCategory.food,
        );
        await otherPhotos.save(id, jpegOf(6, fill));
        await other.updateEntry(e.copyWith(photo: id));
      }
      final made = await other.photosForBackup(await other.snapshot());
      final back = restored(made.journal, made.photos);
      await other.close();
      return back;
    }

    test('the folder ends up holding exactly the file\'s photos; the old journal\'s go', () async {
      await spend('2026-11-20', photo: a);
      await spend('2026-11-21', photo: b);
      final backup = await fromAnotherPhone();
      await store.replaceWith(backup);
      expect(files(), ['$c.jpg', '$d.jpg']);
      expect({for (final e in await store.entries()) e.photo}, {c, d});
      expect(await store.readPhoto(c), jpegOf(6, 3));
      expect(await store.readPhoto(d), jpegOf(6, 4));
    });

    test('this phone\'s own backup, restored here, keeps every photo', () async {
      await spend('2026-11-20', photo: a, fill: 1);
      await spend('2026-11-21', photo: b, fill: 2);
      final made = await store.photosForBackup(await store.snapshot());
      await store.replaceWith(restored(made.journal, made.photos));
      expect(files(), ['$a.jpg', '$b.jpg']);
      expect({for (final e in await store.entries()) e.photo}, {a, b});
      expect(await store.readPhoto(b), jpegOf(4, 2));
    });

    test('a photo that fails to write: nothing changes, nothing of the file\'s stays', () async {
      final backup = await fromAnotherPhone();
      await store.close();
      final failing = _FailingPhotos(folder, failOn: c);
      ids = 0;
      store = await JournalStore.inMemory(clock: clock, newId: () => 'e${++ids}', photos: failing);
      final e = await store.addEntry(
        type: EntryType.spent,
        amountMinor: 100,
        currency: 'THB',
        localDate: '2026-11-20',
        category: SpendCategory.food,
      );
      await failing.save(a, jpegOf(4));
      await store.updateEntry(e.copyWith(photo: a));
      await expectLater(store.replaceWith(backup), throwsA(isA<FileSystemException>()));
      expect([for (final x in await store.entries()) (x.id, x.photo)], [(e.id, a)]);
      expect(files(), ['$a.jpg']);
    });

    test('the journal\'s write failing halfway: the journal and its photos as they '
        'were, the file\'s photos swept', () async {
      final mine = await spend('2026-11-20', photo: a);
      final backup = await fromAnotherPhone();
      await expectLater(
        store.replaceWith(backup, midway: () async => throw StateError('disk full')),
        throwsStateError,
      );
      expect([for (final e in await store.entries()) (e.id, e.photo)], [(mine.id, a)]);
      expect(files(), ['$a.jpg']);
    });

    test('a phone with no photo folder restores the entries without their photos', () async {
      final backup = await fromAnotherPhone();
      final bare = await JournalStore.inMemory(clock: clock);
      addTearDown(bare.close);
      await bare.replaceWith(backup);
      expect([for (final e in await bare.entries()) e.photo], [null, null]);
    });
  });

  group('the file stays under its limit', () {
    test('25 MiB of photos that don\'t compress, sealed, is under 50 MB and opens', () async {
      final random = Random(43);
      final big = jpegOf(backupPhotosMaxBytes);
      for (var i = 4; i < big.length; i++) {
        big[i] = random.nextInt(256);
      }
      final e = await spend('2026-11-20');
      await photos.save(a, big);
      await store.updateEntry(e.copyWith(photo: a));
      final made = await store.photosForBackup(await store.snapshot());
      expect(made.leftOut, 0);
      final sealed = await sealBackup(
        BackupSnapshot(journal: made.journal, photoFiles: made.photos, prefs: prefs).toJson(),
        'correct horse',
        kdf: fast,
      );
      expect(sealed.length, lessThanOrEqualTo(backupMaxBytes));
      final back = BackupSnapshot.fromJson(await openBackup(sealed, 'correct horse'));
      expect(back.journal.photos[a], big);
    }, timeout: const Timeout(Duration(minutes: 4)));
  });
}

/// A photo folder whose writing fails for photo [failOn].
class _FailingPhotos extends ReceiptPhotos {
  _FailingPhotos(super.folder, {required this.failOn}) : super(exclude: (_) async {});
  final String failOn;

  @override
  Future<void> save(String id, Uint8List jpeg) async {
    if (id == failOn) throw FileSystemException('no space left', id);
    await super.save(id, jpeg);
  }
}
