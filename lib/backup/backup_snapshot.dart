// Feature 21, what a backup file carries: the plaintext that backup_file.dart
// seals, schema 8, or 9 when it must be. The person's journal (every entry, goal and repeat, their
// own categories, the journal settings that travel, the wait list, and the
// receipt photos that fit) and the few settings that matter outside it:
// language, appearance, the chosen theme, the pig's name and outfit, and the
// reminder's time.
//
// Never in it: the app lock (its PIN, settings and fail count in secure
// storage, and its plain app_lock.* markers), the device account and its id,
// Plus, first-run markers and other device-only flags. It's built from named
// fields only, never by copying a store or the shared preferences whole.

import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/local_prefs.dart';
import '../data/models.dart' show ReminderTime;
import '../journal/category.dart' show CustomCategory;
import '../pig/pig_name.dart' show normalizePigName;
import 'backup_format.dart' show BackupBytes, BackupTooNew, NotABackup;

/// The plaintext's schema this build writes and the newest it reads. 2:
/// repeats (E), entries in another currency with their rate and home amount
/// (#74), and the pig's name. 3: three journal settings that travel, the
/// round-up switch (feature 28), the days noted "Nothing today" (feature
/// 27) and the gentle milestones celebrated (feature 31), so an older build
/// says it needs updating instead of refusing the file. 4: the receipt
/// photos (feature 43), each as its id and its JPEG in base64, newest first.
/// 5: the wait list (feature 35), a part of its own. 6: the gentle
/// challenge on and the ones done (feature 41), two settings that travel.
/// 7: the category plans (feature 37), a setting that travels. 8: the
/// pig's outfit (feature 46), a pref that travels. 9: a repeat in a
/// category of the person's own (L38); written only when the file holds
/// one (backupSchemaPlain otherwise), so an older build says it needs
/// updating instead of restoring that repeat as unreadable.
const backupSchema = 9;

/// The schema a file with no repeat in a category of your own is written
/// as: byte for byte what builds before schema 9 wrote, so they still
/// restore it.
const backupSchemaPlain = 8;

/// The receipt photos' share of a backup file (feature 43): at most this
/// much JPEG, newest first. The file's own limit is 50 MB, and base64 adds
/// about a third.
const backupPhotosMaxBytes = 25 * 1024 * 1024;

/// One older schema's step to the next: it gets schema n's JSON and returns
/// schema n + 1's.
typedef BackupMigration = Map<String, Object?> Function(Map<String, Object?>);

/// Each older schema's step, by the schema it upgrades, so a file from an
/// older build still restores.
const Map<int, BackupMigration> backupMigrations = {
  1: _schema1To2,
  2: _schema2To3,
  3: _schema3To4,
  4: _schema4To5,
  5: _schema5To6,
  6: _schema6To7,
  7: _schema7To8,
  8: _schema8To9,
};

/// Schema 8 → 9: a schema 8 file has no repeat in a category of your own
/// (L38); everything reads as it is.
Map<String, Object?> _schema8To9(Map<String, Object?> m) {
  if (m['journal'] is! Map<String, Object?>) throw const NotABackup();
  return {...m, 'schema': 9};
}

/// Schema 7 → 8: a schema 7 file has no outfit (feature 46); everything
/// else reads as it is.
Map<String, Object?> _schema7To8(Map<String, Object?> m) {
  if (m['journal'] is! Map<String, Object?>) throw const NotABackup();
  return {...m, 'schema': 8};
}

/// Schema 6 → 7: a schema 6 file has no category plans (feature 37);
/// everything else reads as it is.
Map<String, Object?> _schema6To7(Map<String, Object?> m) {
  if (m['journal'] is! Map<String, Object?>) throw const NotABackup();
  return {...m, 'schema': 7};
}

/// Schema 5 → 6: a schema 5 file has no challenge on and none done (feature
/// 41); everything else reads as it is.
Map<String, Object?> _schema5To6(Map<String, Object?> m) {
  if (m['journal'] is! Map<String, Object?>) throw const NotABackup();
  return {...m, 'schema': 6};
}

/// Schema 4 → 5: a schema 4 file has no wait list (feature 35), so it
/// restores with none; everything else reads as it is.
Map<String, Object?> _schema4To5(Map<String, Object?> m) {
  final journal = m['journal'];
  if (journal is! Map<String, Object?>) throw const NotABackup();
  return {
    ...m,
    'schema': 5,
    'journal': {...journal, 'wants': const <String, Object?>{}},
  };
}

/// Schema 3 → 4: a schema 3 file has no receipt photos.
Map<String, Object?> _schema3To4(Map<String, Object?> m) {
  final journal = m['journal'];
  if (journal is! Map<String, Object?>) throw const NotABackup();
  return {
    ...m,
    'schema': 4,
    'journal': {...journal, 'photos': const <Object?>[]},
  };
}

/// Schema 2 → 3: a schema 2 file has no round-up switch (so it's off), no
/// "Nothing today" days and no milestones among its settings; everything
/// else reads as it is. Restored, its journal checks milestones for the
/// first time, quietly.
Map<String, Object?> _schema2To3(Map<String, Object?> m) {
  if (m['journal'] is! Map<String, Object?>) throw const NotABackup();
  return {...m, 'schema': 3};
}

/// Schema 1 → 2: a schema 1 file has no repeats and no pig's name. Its
/// entries and settings read as they are (schema 2 only adds to them).
Map<String, Object?> _schema1To2(Map<String, Object?> m) {
  final journal = m['journal'];
  final prefs = m['prefs'];
  if (journal is! Map<String, Object?> || prefs is! Map<String, Object?>) {
    throw const NotABackup();
  }
  return {
    ...m,
    'schema': 2,
    'journal': {...journal, 'repeats': const <String, Object?>{}},
    'prefs': {...prefs, 'pig_name': null},
  };
}

/// The journal as JournalStore keeps it (JournalStore.snapshot).
class JournalSnapshot {
  const JournalSnapshot({
    required this.entries,
    required this.goals,
    this.categories = const {},
    this.repeats = const {},
    this.wants = const {},
    required this.settings,
    this.photos = const {},
  });

  /// Every entry, by id, as the store writes it.
  final Map<String, Map<String, Object?>> entries;

  /// Every goal (active, reached and ended), by id, with its stamps.
  final Map<String, Map<String, Object?>> goals;

  /// Your own categories (#49), hidden ones too, by id.
  final Map<String, Map<String, Object?>> categories;

  /// The repeats (E), stopped ones too (their entries still name them), by
  /// id.
  final Map<String, Map<String, Object?>> repeats;

  /// The wait list (feature 35), answered wants too, by id.
  final Map<String, Map<String, Object?>> wants;

  /// The journal settings that travel (JournalStore.travelsWith).
  final Map<String, Object?> settings;

  /// The receipt photos the backup carries (feature 43), by id, newest
  /// first: none in JournalStore.snapshot, the backup's own from
  /// JournalStore.photosForBackup.
  final Map<String, Uint8List> photos;

  /// This snapshot with the parts given changed and every other part as it
  /// is: what derives one snapshot from another, so a part added later is
  /// never left behind by a copy that names each part.
  JournalSnapshot copyWith({
    Map<String, Map<String, Object?>>? entries,
    Map<String, Map<String, Object?>>? goals,
    Map<String, Map<String, Object?>>? categories,
    Map<String, Map<String, Object?>>? repeats,
    Map<String, Map<String, Object?>>? wants,
    Map<String, Object?>? settings,
    Map<String, Uint8List>? photos,
  }) => JournalSnapshot(
    entries: entries ?? this.entries,
    goals: goals ?? this.goals,
    categories: categories ?? this.categories,
    repeats: repeats ?? this.repeats,
    wants: wants ?? this.wants,
    settings: settings ?? this.settings,
    photos: photos ?? this.photos,
  );
}

/// The settings that matter outside the journal.
class PrefsSnapshot {
  const PrefsSnapshot({
    required this.localeCode,
    required this.appearance,
    required this.palette,
    this.outfit,
    required this.reminderTime,
    required this.reminderWasOn,
    this.pigName,
  });

  /// What this phone has now: [prefs]' named fields, and the reminder.
  factory PrefsSnapshot.take(
    LocalPrefs prefs, {
    required bool reminderOn,
    required ReminderTime reminderTime,
  }) => PrefsSnapshot(
    // Me → Language is this phone's setting (feature 33): never in a file.
    localeCode: null,
    appearance: prefs.appearance,
    palette: prefs.palette,
    outfit: prefs.outfit,
    reminderTime: reminderTime,
    reminderWasOn: reminderOn,
    pigName: normalizePigName(prefs.pigName),
  );

  /// A language code. Files keep the key (schema 3's shape) but this
  /// build always writes null, and a restore never applies one: the
  /// language is the phone's own setting (Me → Language, feature 33).
  final String? localeCode;

  /// system | light | dark; null: system.
  final String? appearance;

  /// The chosen theme as stored; it shows only while Plus is live.
  final String? palette;

  /// The pig's outfit's id (feature 46), as this phone keeps it.
  final String? outfit;

  final ReminderTime reminderTime;

  /// Whether the reminder was on. A restore sets it off either way
  /// ([restoredReminder]) and says so when it was on.
  final bool reminderWasOn;

  /// The pig's name (feature 1); null: none. A restore sets it only when
  /// the file has one.
  final String? pigName;

  /// The reminder as a restore sets it: off, at the backup's time. The new
  /// phone has to grant notifications itself.
  ({bool on, ReminderTime time}) get restoredReminder =>
      (on: false, time: reminderTime);
}

/// A receipt photo a backup being made carries (the photo store's forBackup):
/// read only when the sealing reaches it (BackupBytes), so one photo is in
/// memory at a time. Its bytes go in the file as a photo's always have.
abstract class BackupJpeg extends BackupBytes {
  const BackupJpeg();

  /// Its size in bytes, counted against the photos' share of the file.
  int get length;
}

/// A [BackupJpeg] in its file, read from there.
class BackupJpegFile extends BackupJpeg {
  const BackupJpegFile(this.path, this.length);

  final String path;

  @override
  final int length;

  @override
  Uint8List read() => File(path).readAsBytesSync();
}

/// A whole backup's plaintext.
class BackupSnapshot {
  const BackupSnapshot({
    required this.journal,
    required this.prefs,
    this.photoFiles = const {},
  });

  final JournalSnapshot journal;
  final PrefsSnapshot prefs;

  /// The receipt photos a backup being made carries, newest first, each read
  /// as the file is written (JournalStore.photosForBackup); after any in
  /// [journal]'s own photos (a restored file's, as bytes).
  final Map<String, BackupJpeg> photoFiles;

  /// Whether a repeat is in a category of the person's own: only then is
  /// the file schema 9 (L38).
  bool get _ownCategoryRepeat => journal.repeats.values.any(
    (r) => CustomCategory.isCustomId(r['category']),
  );

  Map<String, Object?> toJson() => {
    'schema': _ownCategoryRepeat ? backupSchema : backupSchemaPlain,
    'journal': {
      'entries': journal.entries,
      'goals': journal.goals,
      'categories': journal.categories,
      'repeats': journal.repeats,
      'wants': journal.wants,
      'settings': journal.settings,
      'photos': [
        for (final MapEntry(:key, :value) in journal.photos.entries)
          {'id': key, 'jpeg': base64.encode(value)},
        for (final MapEntry(:key, :value) in photoFiles.entries)
          {'id': key, 'jpeg': value},
      ],
    },
    'prefs': {
      'locale': prefs.localeCode,
      'appearance': prefs.appearance,
      'palette': prefs.palette,
      'outfit': prefs.outfit,
      'reminder_time': prefs.reminderTime.wire,
      'reminder_on': prefs.reminderWasOn,
      'pig_name': prefs.pigName,
    },
  };

  /// [json] (what openBackup returned) as a snapshot. Its shape is checked
  /// here: [NotABackup] for anything this build can't read, [BackupTooNew]
  /// for a newer schema; an older schema is migrated first. Its content (the
  /// entries, goals and settings) is checked by JournalStore before anything
  /// is replaced.
  static BackupSnapshot fromJson(
    Object? json, {
    @visibleForTesting Map<int, BackupMigration> migrations = backupMigrations,
    @visibleForTesting int schema = backupSchema,
  }) {
    if (json is! Map<String, Object?>) throw const NotABackup();
    var map = json;
    final written = map['schema'];
    if (written is! int || written < 1) throw const NotABackup();
    if (written > schema) throw const BackupTooNew();
    var from = written;
    while (from < schema) {
      final step = migrations[from];
      if (step == null) throw const NotABackup();
      map = step(map);
      from += 1;
    }
    final journal = map['journal'];
    final prefs = map['prefs'];
    if (journal is! Map<String, Object?> || prefs is! Map<String, Object?>) {
      throw const NotABackup();
    }
    return BackupSnapshot(
      journal: JournalSnapshot(
        entries: _records(journal['entries']),
        goals: _records(journal['goals']),
        // Your own categories: none when a file has no such part.
        categories: journal.containsKey('categories')
            ? _records(journal['categories'])
            : const {},
        repeats: _records(journal['repeats']),
        wants: _records(journal['wants']),
        settings: _map(journal['settings']),
        photos: _photos(journal['photos']),
      ),
      prefs: PrefsSnapshot(
        localeCode: _optionalString(prefs['locale']),
        appearance: _optionalString(prefs['appearance']),
        palette: _optionalString(prefs['palette']),
        outfit: _optionalString(prefs['outfit']),
        reminderTime: _time(prefs['reminder_time']),
        reminderWasOn: _bool(prefs['reminder_on']),
        pigName: _optionalString(prefs['pig_name']),
      ),
    );
  }
}

Map<String, Object?> _map(Object? value) =>
    value is Map<String, Object?> ? value : throw const NotABackup();

Map<String, Map<String, Object?>> _records(Object? value) {
  final records = <String, Map<String, Object?>>{};
  for (final MapEntry(:key, :value) in _map(value).entries) {
    if (key.isEmpty) throw const NotABackup();
    records[key] = _map(value);
  }
  return records;
}

/// The receipt photos part, in the file's order: each its id and its JPEG,
/// in base64 as the file has it or already its bytes ([decodeBackupPhotos]),
/// an id once. What the photos hold is checked by JournalStore.
Map<String, Uint8List> _photos(Object? value) {
  if (value is! List<Object?>) throw const NotABackup();
  final photos = <String, Uint8List>{};
  for (final item in value) {
    if (item is! Map<String, Object?>) throw const NotABackup();
    final id = item['id'];
    final jpeg = item['jpeg'];
    if (id is! String || photos.containsKey(id)) throw const NotABackup();
    if (jpeg is Uint8List) {
      photos[id] = jpeg;
      continue;
    }
    if (jpeg is! String) throw const NotABackup();
    try {
      photos[id] = base64.decode(jpeg);
    } on FormatException {
      throw const NotABackup();
    }
  }
  return photos;
}

/// [json] (what openBackup returned) with each receipt photo's base64 turned
/// into its bytes, in place, one photo at a time. The opening isolate does
/// this, so a restore never holds every photo's base64 and every photo's
/// bytes at once; the bytes cross back without a copy. Anything this build
/// can't read is left as it is, for [BackupSnapshot.fromJson] to refuse.
Object? decodeBackupPhotos(Object? json) {
  if (json is! Map<String, Object?>) return json;
  final journal = json['journal'];
  if (journal is! Map<String, Object?>) return json;
  final photos = journal['photos'];
  if (photos is! List<Object?>) return json;
  for (final item in photos) {
    if (item is! Map<String, Object?>) continue;
    final jpeg = item['jpeg'];
    if (jpeg is! String) continue;
    try {
      item['jpeg'] = base64.decode(jpeg);
    } on FormatException {
      // Left as it is: fromJson refuses it.
    }
  }
  return json;
}

String? _optionalString(Object? value) => switch (value) {
  null => null,
  final String s => s,
  _ => throw const NotABackup(),
};

bool _bool(Object? value) =>
    value is bool ? value : throw const NotABackup();

final _wireTime = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$');

ReminderTime _time(Object? value) {
  final m = value is String ? _wireTime.firstMatch(value) : null;
  if (m == null) throw const NotABackup();
  return ReminderTime(int.parse(m[1]!), int.parse(m[2]!));
}
