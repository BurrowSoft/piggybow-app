// Feature 43: a receipt photo from the camera or the gallery, through the
// system's own picker and camera app (image_picker). No permission on
// Android (the system photo picker, and the camera app through an intent);
// on iPhone the system photo picker needs none, and the camera asks once
// (NSCameraUsageDescription).
//
// The picker hands over a file in the app's cache (Android) or tmp folder
// (iPhone), already at most 1600 pixels on its long side. The app makes its
// own copy from it (compressReceipt, off the UI thread), and the picker's
// file, and anything else the picker left, is deleted right then; what an
// app killed halfway left is swept at every start ([sweep]).
//
// Through image_picker's own Android and iOS implementations and its
// platform interface, not the app-facing package, whose desktop ones bring
// file_selector (which copies every pick into the cache).

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:path_provider/path_provider.dart';

import 'receipt_compress.dart';

enum ReceiptSource { camera, gallery }

/// What a pick came to.
sealed class ReceiptPick {
  const ReceiptPick();
}

/// The app's copy, ready to keep (no metadata, at most 1600 pixels).
class ReceiptPicked extends ReceiptPick {
  const ReceiptPicked(this.jpeg);
  final Uint8List jpeg;
}

/// The person closed the picker or the camera without a photo.
class ReceiptCancelled extends ReceiptPick {
  const ReceiptCancelled();
}

/// iPhone: the camera isn't allowed (Settings).
class ReceiptCameraDenied extends ReceiptPick {
  const ReceiptCameraDenied();
}

/// It couldn't be read or copied: "Couldn't add that photo."
class ReceiptFailed extends ReceiptPick {
  const ReceiptFailed();
}

/// The picker's own files, by name, where image_picker 0.8.13 writes them
/// (read from its sources):
/// - Android, in Context.getCacheDir():
///   - a camera photo: `File.createTempFile(<uuid>, <ext>)`, so
///     `<uuid><digits><ext>` (ImagePickerDelegate.createTemporaryWritableFile);
///   - a gallery pick: copied into a folder `<uuid>/` there, as
///     `<uuid>/<its name>` (FileUtils.getPathFromUri);
///   - a resized copy: `scaled_<name>` (ImageResizer).
/// - iPhone, in NSTemporaryDirectory(): `image_picker_<a unique string><ext>`
///   (ImagePickerPhotoAssetUtil.temporaryFilePath).
/// Nothing else the app keeps in those folders has such a name.
bool isPickerLeftover(String name, {required bool ios}) {
  const uuid = r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
  final ext = r'\.(jpe?g|png|heic|heif|webp|gif)';
  if (ios) return RegExp('^image_picker_[0-9A-Fa-f-]+$ext\$', caseSensitive: false).hasMatch(name);
  return RegExp('^$uuid\$').hasMatch(name) ||
      RegExp('^$uuid\\d*$ext\$', caseSensitive: false).hasMatch(name) ||
      RegExp('^scaled_.+$ext\$', caseSensitive: false).hasMatch(name);
}

class ReceiptPicker {
  ReceiptPicker({
    ImagePickerPlatform? picker,
    Future<Directory> Function()? leftovers,
    bool? ios,
    Future<Uint8List> Function(Uint8List)? compress,
  }) : _picker = picker ?? ImagePickerPlatform.instance,
       _ios = ios ?? Platform.isIOS,
       // Where the picker writes: Android's cache folder (path_provider's
       // temporary one); on iPhone the app's tmp folder (Dart's systemTemp),
       // not path_provider's, which is Library/Caches there.
       _leftovers = leftovers ?? ((ios ?? Platform.isIOS) ? () async => Directory.systemTemp : getTemporaryDirectory),
       _compress = compress ?? ((bytes) => compute(compressReceipt, bytes));

  final ImagePickerPlatform _picker;
  final Future<Directory> Function() _leftovers;
  final bool _ios;
  final Future<Uint8List> Function(Uint8List) _compress;

  /// One photo from [source], as the app's copy. The picker's file is
  /// deleted before this returns, whatever happened.
  Future<ReceiptPick> pick(ReceiptSource source) async {
    XFile? file;
    try {
      file = await _picker.getImageFromSource(
        source: source == ReceiptSource.camera ? ImageSource.camera : ImageSource.gallery,
        options: ImagePickerOptions(
          // The picker makes it small first (and an iPhone's HEIC a JPEG),
          // so the copy never decodes a full-size photo.
          maxWidth: receiptMaxSide.toDouble(),
          maxHeight: receiptMaxSide.toDouble(),
          imageQuality: 100,
          // No photo-library access on iPhone: the picker alone.
          requestFullMetadata: false,
        ),
      );
      if (file == null) return const ReceiptCancelled();
      return ReceiptPicked(await _compress(await file.readAsBytes()));
    } on PlatformException catch (e) {
      return e.code == 'camera_access_denied' ? const ReceiptCameraDenied() : const ReceiptFailed();
    } on Object {
      return const ReceiptFailed();
    } finally {
      if (file != null) await _delete(File(file.path));
      await sweep();
    }
  }

  /// Android, at a start with a draft (restoreDraft): the photo a pick got
  /// for an app closed meanwhile (the picker's lost data), as the app's
  /// copy, made as [pick] makes it; null when there's none, and on an
  /// iPhone. The picker's files are deleted either way.
  Future<ReceiptPick?> recoverLost() async {
    if (_ios) return null;
    final List<XFile> files;
    final PlatformException? problem;
    try {
      final lost = await _picker.getLostData();
      files = lost.files ?? [?lost.file];
      problem = lost.exception;
    } on Object {
      return null;
    }
    try {
      if (files.isNotEmpty) return ReceiptPicked(await _compress(await files.last.readAsBytes()));
      if (problem == null) return null;
      return problem.code == 'camera_access_denied' ? const ReceiptCameraDenied() : const ReceiptFailed();
    } on Object {
      return const ReceiptFailed();
    } finally {
      for (final f in files) {
        await _delete(File(f.path));
      }
    }
  }

  /// Deletes every file the picker left: after each pick, and at every
  /// start (an app killed halfway, or a pick Android kept for a restart
  /// that no draft took: restoreDraft).
  Future<void> sweep() async {
    try {
      if (!_ios) {
        final lost = await _picker.getLostData();
        for (final f in lost.files ?? const <XFile>[]) {
          await _delete(File(f.path));
        }
      }
    } on Object {
      // Nothing kept, or no picker here (a test): the folder sweep below.
    }
    try {
      final dir = await _leftovers();
      if (!await dir.exists()) return;
      await for (final item in dir.list(followLinks: false)) {
        if (isPickerLeftover(item.uri.pathSegments.where((s) => s.isNotEmpty).last, ios: _ios)) {
          await item.delete(recursive: true);
        }
      }
    } on Object {
      // Tried again at the next pick or start.
    }
  }

  static Future<void> _delete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on Object {
      // The sweep takes it.
    }
  }
}
