// Feature 43, receipt photos: the app's own copies, one per entry at most,
// kept only in this folder inside the app's private support folder, never in
// the phone's own backup. On Android the backup rules name only the journal
// and the settings, so the folder is left out already; on iOS the app marks
// it isExcludedFromBackup, as it does the journal's folder (core/backup.dart,
// on the settings channel AppDelegate.swift answers), before the first photo
// is written and again at every start, as a restore can clear the mark. A
// photo the mark failed for is never written.
//
// Each file is `<id>.jpg`, the id a lowercase v4 uuid: an entry keeps only
// the id, and nothing else is ever read as one, so no name is ever a path.
// JournalStore decides when a photo goes; this only keeps the files.

import 'dart:io';
import 'dart:typed_data';

import '../backup/backup_snapshot.dart' show BackupJpeg, BackupJpegFile;
import '../core/backup.dart' show excludeFromBackup;

class ReceiptPhotos {
  ReceiptPhotos(this.folder, {Future<void> Function(String path)? exclude})
    : _exclude = exclude ?? markOutOfBackup;

  /// The folder inside [support], the folder the journal file is in: the
  /// app's private support folder (on Android, files/), or a test's.
  factory ReceiptPhotos.inside(Directory support) =>
      ReceiptPhotos(Directory('${support.path}/$folderName'));

  /// Its name, inside the app's support folder.
  static const folderName = 'receipt_photos';

  final Directory folder;
  final Future<void> Function(String path) _exclude;

  static final _id = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  /// Whether [value] is a photo id: a lowercase v4 uuid, nothing else.
  static bool isId(Object? value) => value is String && _id.hasMatch(value);

  static String _checked(String id) =>
      isId(id) ? id : throw ArgumentError.value(id, 'id', 'not a photo id');

  File _file(String id) => File('${folder.path}/${_checked(id)}.jpg');

  /// Makes the folder and marks it out of the phone's own backup: at every
  /// start, and before a photo is written.
  Future<void> prepare() async {
    await folder.create(recursive: true);
    await _exclude(folder.path);
  }

  /// Keeps [jpeg] as photo [id]: written next to it first, then renamed, so
  /// a photo is there whole or not at all (a half-written one is swept).
  Future<void> save(String id, Uint8List jpeg) async {
    final file = _file(id);
    await prepare();
    final part = File('${file.path}.part');
    await part.writeAsBytes(jpeg, flush: true);
    await part.rename(file.path);
  }

  /// Photo [id]'s bytes, or null when it isn't there.
  Future<Uint8List?> read(String id) async {
    final file = _file(id);
    return await file.exists() ? file.readAsBytes() : null;
  }

  /// Photo [id] as a backup carries it: its file and its size, read only
  /// when the backup reaches it, one photo at a time. Null when it isn't
  /// there.
  Future<BackupJpeg?> forBackup(String id) async {
    final file = _file(id);
    try {
      return BackupJpegFile(file.path, await file.length());
    } on FileSystemException {
      return null;
    }
  }

  /// Deletes photo [id]; one that isn't there is fine.
  Future<void> delete(String id) async {
    final file = _file(id);
    if (await file.exists()) await file.delete();
  }

  /// Deletes everything in the folder but the photos [ids] name: a photo no
  /// entry names, a half-written one, anything else.
  Future<void> keepOnly(Set<String> ids) async {
    if (!await folder.exists()) return;
    final keep = {for (final id in ids) if (isId(id)) '$id.jpg'};
    await for (final item in folder.list(followLinks: false)) {
      if (item is File && keep.contains(item.uri.pathSegments.last)) continue;
      await item.delete(recursive: true);
    }
  }

  /// Deletes the folder and every photo in it (Delete all my data).
  Future<void> wipe() async {
    if (await folder.exists()) await folder.delete(recursive: true);
  }
}

/// The system's part of keeping [path] out of the phone's own backup: iOS
/// marks it (excludeFromBackup, the journal's own), and a folder it couldn't
/// mark is an error, so no photo is written in it; on Android the backup
/// rules already leave it out.
Future<void> markOutOfBackup(String path) async {
  if (!Platform.isIOS) return;
  if (!await excludeFromBackup(path)) {
    throw FileSystemException('not kept out of the backup', path);
  }
}
