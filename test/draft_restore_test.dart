import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:piggybow/journal/draft_restore.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/entry_draft.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/journal/receipt_picker.dart';

import 'helpers.dart';
import 'helpers/receipt_fakes.dart';

/// The system's picker: what it kept for an app closed during a pick (its
/// lost data), handed over once, as Android does.
class _Platform extends ImagePickerPlatform {
  _Platform(this.lost);
  final List<XFile> lost;
  int reads = 0;

  @override
  Future<LostDataResponse> getLostData() async {
    reads++;
    if (lost.isEmpty || reads > 1) return LostDataResponse.empty();
    return LostDataResponse(files: lost, type: RetrieveType.image);
  }
}

/// A draft file that can be read but not written.
class _ReadOnlyDrafts extends MemoryDraftFile {
  @override
  Future<void> write(String value) async => throw const FileSystemException('read-only');
}

/// Feature 43, at a start (restoreDraft): the draft a pick left, with the
/// camera's photo the picker kept, made into the app's copy as a pick
/// makes it; never decoded twice; and the picker's leftovers swept
/// whatever happens.
void main() {
  late Directory dir;
  late MemoryReceiptPhotos photos;
  late MemoryDraftFile drafts;
  late JournalStore journal;
  late List<Uint8List> copied;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('draft_restore_test');
    photos = MemoryReceiptPhotos();
    drafts = MemoryDraftFile();
    journal = await JournalStore.inMemory(clock: testClock, photos: photos, drafts: drafts);
    copied = [];
  });
  tearDown(() async {
    await journal.close();
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  /// The camera's photo, as the picker left it in its folder.
  XFile cameraPhoto() =>
      XFile((File('${dir.path}/0f8fad5b-d9cb-469f-a165-70867728950e42.jpg')..writeAsBytesSync([1, 2, 3])).path);

  ReceiptPicker pickerWith(_Platform platform, {bool ios = false, Future<Uint8List> Function(Uint8List)? compress}) =>
      ReceiptPicker(
        picker: platform,
        leftovers: () async => dir,
        ios: ios,
        compress:
            compress ??
            (bytes) async {
              copied.add(bytes);
              return jpeg(9);
            },
      );

  List<String> left() => [for (final f in dir.listSync()) f.uri.pathSegments.last];

  const draft = EntryDraft(type: EntryType.spent, amount: '45', note: 'Market');

  test("a draft and the camera's lost photo: the photo made into the app's copy, kept as the draft's", () async {
    await journal.saveDraft(draft);
    final back = await restoreDraft(journal: journal, picker: pickerWith(_Platform([cameraPhoto()])));
    expect(back?.note, 'Market', reason: 'the draft');
    expect(copied, [
      [1, 2, 3],
    ], reason: "the copy made from the camera's photo");
    final photo = back!.photo;
    expect(photo, isNotNull);
    expect(photos.files[photo], jpeg(9));
    expect(back.picked, {photo}, reason: 'discarded unless Save keeps it');
    expect(left(), isEmpty, reason: "the picker's file is gone");
    expect((await journal.pendingDraft())?.photo, photo, reason: 'kept with the draft');
  });

  test('marked as tried before the copy, so a photo whose copy closes the app is never tried again', () async {
    await journal.saveDraft(draft);
    String? whileCopying;
    await restoreDraft(
      journal: journal,
      picker: pickerWith(
        _Platform([cameraPhoto()]),
        compress: (bytes) async {
          whileCopying = drafts.text;
          return jpeg(9);
        },
      ),
    );
    expect(whileCopying, isNotNull, reason: 'copied');
    expect((jsonDecode(whileCopying!) as Map<String, Object?>)['recover_tried'], isTrue);
  });

  test('tried once already: the lost photo is never copied, only swept, and the draft comes back without it', () async {
    await journal.saveDraft(draft.tried());
    final back = await restoreDraft(journal: journal, picker: pickerWith(_Platform([cameraPhoto()])));
    expect(back?.note, 'Market', reason: 'the draft');
    expect(back?.photo, isNull);
    expect(copied, isEmpty, reason: 'never decoded again');
    expect(left(), isEmpty, reason: 'swept');
  });

  test('no draft: the lost photo is never copied, only swept', () async {
    final back = await restoreDraft(journal: journal, picker: pickerWith(_Platform([cameraPhoto()])));
    expect(back, isNull);
    expect(copied, isEmpty);
    expect(left(), isEmpty);
  });

  test('the copy fails: the draft comes back without the photo, and the leftovers are swept', () async {
    await journal.saveDraft(draft);
    final back = await restoreDraft(
      journal: journal,
      picker: pickerWith(_Platform([cameraPhoto()]), compress: (_) async => throw const FormatException('no')),
    );
    expect(back?.note, 'Market', reason: 'the draft');
    expect(back?.photo, isNull);
    expect(photos.files, isEmpty);
    expect(left(), isEmpty);
  });

  test("the mark can't be kept: nothing is copied, the draft comes back without the photo, and the leftovers are swept", () async {
    final readOnly = _ReadOnlyDrafts()
      ..text = jsonEncode({'saved_at': testClock.nowUtc().toIso8601String(), ...draft.toJson()});
    final other = await JournalStore.inMemory(clock: testClock, photos: photos, drafts: readOnly);
    addTearDown(other.close);
    final back = await restoreDraft(journal: other, picker: pickerWith(_Platform([cameraPhoto()])));
    expect(back?.note, 'Market', reason: 'the draft');
    expect(back?.photo, isNull);
    expect(copied, isEmpty);
    expect(left(), isEmpty);
  });

  test('on an iPhone nothing is recovered: the draft comes back as it was', () async {
    await journal.saveDraft(draft);
    final platform = _Platform([cameraPhoto()]);
    final back = await restoreDraft(journal: journal, picker: pickerWith(platform, ios: true));
    expect(back?.note, 'Market', reason: 'the draft');
    expect(back?.photo, isNull);
    expect(platform.reads, 0, reason: 'an iPhone keeps no lost data');
    expect(copied, isEmpty);
  });
}
