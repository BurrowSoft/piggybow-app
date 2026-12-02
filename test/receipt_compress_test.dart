import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:piggybow/journal/receipt_compress.dart';

/// Feature 43: the copy the app keeps carries no metadata at all (read from
/// its saved bytes), is turned the way the photo was taken, is at most 1600
/// pixels on its long side, and is a JPEG at quality 80.
void main() {
  /// A photo as a phone writes one: 40×20, red on its left half, blue on
  /// the right, with an orientation tag, a place, a camera name, an ICC
  /// profile, and a comment and an XMP-like APP1 segment added by hand.
  Uint8List phonePhoto({int width = 40, int height = 20, int orientation = 6}) {
    final image = img.Image(width: width, height: height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        image.setPixelRgb(x, y, x < width ~/ 2 ? 255 : 0, 0, x < width ~/ 2 ? 0 : 255);
      }
    }
    image.exif.imageIfd.orientation = orientation;
    image.exif.imageIfd.software = 'Some Phone Camera';
    image.exif.gpsIfd.setGpsLocation(latitude: 13.7563, longitude: 100.5018);
    image.iccProfile = img.IccProfile('sRGB', img.IccProfileCompression.none, Uint8List.fromList(List.filled(64, 7)));
    final jpeg = img.encodeJpg(image);
    // A comment (COM) and another APP1 right after the start of image.
    final comment = [0xFF, 0xFE, 0x00, 0x0A, ...'Bangkok!'.codeUnits];
    final xmp = [0xFF, 0xE1, 0x00, 0x08, ...'xmp:x'.codeUnits, 0];
    return Uint8List.fromList([...jpeg.sublist(0, 2), ...comment, ...xmp, ...jpeg.sublist(2)]);
  }

  test('the input really has the metadata the test means', () {
    final segments = jpegMetadataSegments(phonePhoto());
    expect(segments, containsAll(['APP1', 'APP2', 'COM']));
  });

  test("the copy's bytes hold no metadata segment: no EXIF, no XMP, no ICC, no comment", () {
    final copy = compressReceipt(phonePhoto());
    expect(jpegMetadataSegments(copy), isEmpty);
    // Nothing of the place, the camera or the comment, anywhere in the bytes.
    final text = String.fromCharCodes(copy);
    for (final s in ['Exif', 'Some Phone Camera', 'Bangkok', 'xmp', 'sRGB', 'ICC_PROFILE']) {
      expect(text.contains(s), isFalse, reason: s);
    }
    final decoded = img.decodeJpg(copy)!;
    expect(decoded.exif.isEmpty, isTrue);
    expect(decoded.iccProfile, isNull);
  });

  /// The width and height a JPEG's own frame header (SOF0 or SOF2) says:
  /// what the file holds, before any decoder turns it by an EXIF tag.
  (int, int) frameSize(Uint8List jpeg) {
    var i = 2;
    while (i + 9 < jpeg.length) {
      final marker = jpeg[i + 1];
      final length = (jpeg[i + 2] << 8) | jpeg[i + 3];
      if (marker == 0xC0 || marker == 0xC2) {
        return ((jpeg[i + 7] << 8) | jpeg[i + 8], (jpeg[i + 5] << 8) | jpeg[i + 6]);
      }
      i += 2 + length;
    }
    throw StateError('no frame header');
  }

  test('the orientation is baked into the pixels: a photo taken turned (6) comes out upright', () {
    final copy = compressReceipt(phonePhoto());
    // The file itself is 20×40: the decoder's own turning (by an EXIF tag)
    // can't make an unturned copy look right.
    expect(frameSize(phonePhoto()), (40, 20));
    expect(frameSize(copy), (20, 40));
    final decoded = img.decodeJpg(copy)!;
    // 40×20 turned a quarter clockwise is 20×40, and the left half (red)
    // is now the top half.
    expect((decoded.width, decoded.height), (20, 40));
    final top = decoded.getPixel(10, 5);
    final bottom = decoded.getPixel(10, 35);
    expect(top.r, greaterThan(200));
    expect(top.b, lessThan(60));
    expect(bottom.b, greaterThan(200));
    expect(bottom.r, lessThan(60));
  });

  test('the long side is at most 1600, the shape kept; a small photo keeps its size', () {
    final wide = img.decodeJpg(compressReceipt(phonePhoto(width: 3200, height: 1000, orientation: 1)))!;
    expect((wide.width, wide.height), (1600, 500));
    final tall = img.decodeJpg(compressReceipt(phonePhoto(width: 900, height: 2400, orientation: 1)))!;
    expect((tall.width, tall.height), (600, 1600));
    final small = img.decodeJpg(compressReceipt(phonePhoto(width: 300, height: 200, orientation: 1)))!;
    expect((small.width, small.height), (300, 200));
  });

  test('the saved copy ends at the end of its image: nothing a phone appended after it survives', () {
    final appended = Uint8List.fromList([...phonePhoto(), ...'trailing metadata block, Bangkok'.codeUnits]);
    final copy = compressReceipt(appended);
    expect(copy.sublist(copy.length - 2), [0xFF, 0xD9]);
    expect(String.fromCharCodes(copy).contains('trailing'), isFalse);
  });

  test('the segment reader: headers then the end of the image is a JPEG with no metadata', () {
    expect(jpegMetadataSegments(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, 0xFF, 0xD9])), isEmpty);
    expect(
      jpegMetadataSegments(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x04, 0x00, 0x00, 0xFF, 0xD9])),
      ['APP1'],
    );
  });

  test('anything that is not an image is refused', () {
    expect(() => compressReceipt(Uint8List.fromList([1, 2, 3])), throwsA(isA<ReceiptPhotoRefused>()));
    expect(jpegMetadataSegments(Uint8List.fromList([1, 2, 3, 4])), ['not a JPEG']);
  });

  test('the numbers: 1600 and quality 80', () {
    expect(receiptMaxSide, 1600);
    expect(receiptQuality, 80);
  });
}
