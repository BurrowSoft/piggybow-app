import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:piggybow/journal/receipt_picker.dart';

/// Feature 43: the picker's own file is deleted right after the app's copy
/// is made, whatever happened, and whatever else it left is swept then and
/// at every start; nothing else in the folder is touched.
class _FakePicker extends ImagePicker {
  _FakePicker(this.onPick, {this.lost = const []});
  final Future<XFile?> Function(ImageSource source) onPick;
  final List<XFile> lost;
  final calls = <String>[];

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) {
    calls.add('$source $maxWidth $maxHeight $imageQuality $requestFullMetadata');
    return onPick(source);
  }

  @override
  Future<LostDataResponse> retrieveLostData() async =>
      lost.isEmpty ? LostDataResponse.empty() : LostDataResponse(files: lost, type: RetrieveType.image);
}

void main() {
  const uuid = '0f8fad5b-d9cb-469f-a165-70867728950e';
  late Directory dir;
  final copy = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);

  setUp(() async => dir = await Directory.systemTemp.createTemp('receipt_picker_test'));
  tearDown(() async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  List<String> names() => [for (final f in dir.listSync()) f.uri.pathSegments.where((s) => s.isNotEmpty).last]..sort();

  File write(String name) => File('${dir.path}/$name')..writeAsBytesSync([1, 2, 3]);

  ReceiptPicker pickerWith(_FakePicker fake, {bool ios = false, Future<Uint8List> Function(Uint8List)? compress}) =>
      ReceiptPicker(picker: fake, leftovers: () async => dir, ios: ios, compress: compress ?? (_) async => copy);

  test("the picker's names, and nothing else's", () {
    for (final name in ['$uuid.jpg', '${uuid}123456.jpg', uuid, 'scaled_$uuid.jpg', 'scaled_IMG_1.HEIC']) {
      expect(isPickerLeftover(name, ios: false), isTrue, reason: name);
    }
    expect(isPickerLeftover('image_picker_6A3B-1C.jpg', ios: true), isTrue);
    for (final name in ['export.csv', 'journal.db', 'piggybow-backup.pbk', 'receipt_photos', 'image_picker_x.jpg', 'notes.txt']) {
      expect(isPickerLeftover(name, ios: false), isFalse, reason: name);
    }
    expect(isPickerLeftover('$uuid.jpg', ios: true), isFalse);
  });

  test('a pick: the copy comes back, small and without metadata asked of the picker, '
      'and the original and every leftover are gone; other files stay', () async {
    write('export.csv');
    write('scaled_$uuid.jpg');
    Directory('${dir.path}/7c9e6679-7425-40de-944b-e07fc1f90ae7').createSync();
    final fake = _FakePicker((_) async => XFile(write('${uuid}42.jpg').path));
    final result = await pickerWith(fake).pick(ReceiptSource.camera);
    expect(result, isA<ReceiptPicked>());
    expect((result as ReceiptPicked).jpeg, copy);
    expect(fake.calls, ['ImageSource.camera 1600.0 1600.0 100 false']);
    expect(names(), ['export.csv']);
  });

  test('the original is deleted even when the copy fails', () async {
    final fake = _FakePicker((_) async => XFile(write('$uuid.jpg').path));
    final result = await pickerWith(fake, compress: (_) async => throw const FormatException('no')).pick(ReceiptSource.gallery);
    expect(result, isA<ReceiptFailed>());
    expect(names(), isEmpty);
  });

  test('closed without a photo; the camera refused on iPhone; any other error', () async {
    expect(await pickerWith(_FakePicker((_) async => null)).pick(ReceiptSource.gallery), isA<ReceiptCancelled>());
    expect(
      await pickerWith(_FakePicker((_) async => throw PlatformException(code: 'camera_access_denied')), ios: true)
          .pick(ReceiptSource.camera),
      isA<ReceiptCameraDenied>(),
    );
    expect(
      await pickerWith(_FakePicker((_) async => throw PlatformException(code: 'no_available_camera'))).pick(ReceiptSource.camera),
      isA<ReceiptFailed>(),
    );
  });

  test('at start: what an app killed halfway left goes, and a pick Android kept is never used', () async {
    final kept = write('${uuid}9.jpg');
    write('image_picker_ABC.jpg');
    write('export.csv');
    final fake = _FakePicker((_) async => null, lost: [XFile(kept.path)]);
    await pickerWith(fake).sweep();
    expect(names(), ['export.csv', 'image_picker_ABC.jpg']);
    // On iPhone, its own names.
    await pickerWith(_FakePicker((_) async => null), ios: true).sweep();
    expect(names(), ['export.csv']);
  });
}
