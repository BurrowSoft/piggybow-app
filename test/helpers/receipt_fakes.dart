// Receipt photos (feature 43) for tests: a folder in memory (a widget
// test's fake clock can't wait for real files), a picker that answers
// what the test says, and small JPEGs.

import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:piggybow/backup/backup_snapshot.dart' show BackupJpeg;
import 'package:piggybow/journal/entry_draft.dart';
import 'package:piggybow/journal/receipt_photos.dart';
import 'package:piggybow/journal/receipt_picker.dart';

/// Photos in memory: a widget test's fake clock can't wait for real files.
class MemoryReceiptPhotos extends ReceiptPhotos {
  MemoryReceiptPhotos() : super(Directory('unused'), exclude: (_) async {});
  final files = <String, Uint8List>{};

  @override
  Future<void> prepare() async {}
  @override
  Future<void> save(String id, Uint8List jpeg) async => files[id] = jpeg;
  @override
  Future<Uint8List?> read(String id) async => files[id];
  @override
  Future<BackupJpeg?> forBackup(String id) async => switch (files[id]) {
    final jpeg? => _MemoryJpeg(jpeg),
    null => null,
  };
  @override
  Future<void> delete(String id) async => files.remove(id);
  @override
  Future<void> keepOnly(Set<String> ids) async => files.removeWhere((k, _) => !ids.contains(k));
  @override
  Future<void> wipe() async => files.clear();
}

/// A photo in memory, as a backup carries it.
class _MemoryJpeg extends BackupJpeg {
  const _MemoryJpeg(this.bytes);

  final Uint8List bytes;

  @override
  int get length => bytes.length;

  @override
  Uint8List read() => bytes;
}

/// The system's picker, answering what the test says.
class FakeReceiptPicker extends ReceiptPicker {
  FakeReceiptPicker() : super(ios: false, leftovers: () async => Directory.systemTemp);
  final answers = <ReceiptPick>[];
  final asked = <ReceiptSource>[];

  /// Called as a pick starts, while the camera or the gallery would be up.
  void Function()? onPick;

  /// What the picker kept for an app closed during a pick (its lost data),
  /// already copied; taken once.
  ReceiptPick? lost;
  int sweeps = 0;

  @override
  Future<ReceiptPick> pick(ReceiptSource source) async {
    asked.add(source);
    onPick?.call();
    return answers.removeAt(0);
  }

  @override
  Future<ReceiptPick?> recoverLost() async {
    final found = lost;
    lost = null;
    return found;
  }

  @override
  Future<void> sweep() async => sweeps++;
}

/// The entry sheet's draft file, in memory.
class MemoryDraftFile extends DraftFile {
  MemoryDraftFile() : super(File('unused'));
  String? text;

  @override
  Future<String?> read() async => text;
  @override
  Future<void> write(String value) async => text = value;
  @override
  Future<void> delete() async => text = null;
}

/// A JPEG without metadata (what compressReceipt makes): SOI, a JFIF APP0, EOI.
Uint8List jpeg(int n) => Uint8List.fromList([
  0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, n, //
  0xFF, 0xD9,
]);

/// A receipt-like picture, as the app keeps one (a JPEG without metadata):
/// pale paper with dark lines, [width]×[height].
Uint8List receiptPicture({int width = 300, int height = 450}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(246, 242, 232));
  for (var y = 30; y < height - 30; y += 24) {
    img.fillRect(image, x1: 24, y1: y, x2: width - (y % 48 == 6 ? 90 : 24), y2: y + 6, color: img.ColorRgb8(60, 60, 70));
  }
  return img.encodeJpg(image, quality: 80, chroma: img.JpegChroma.yuv420);
}
