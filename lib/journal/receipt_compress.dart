// Feature 43: the app's copy of a receipt photo. Whatever the picker or the
// camera gave, the copy is a JPEG at quality 80, at most 1600 pixels on its
// long side, turned the way the photo was taken (its orientation baked into
// the pixels), and with no metadata at all: no EXIF (so no place, time or
// camera), no ICC profile, no comment. Before it's kept, its bytes are read
// back, and a copy with any metadata segment is refused.
//
// Pure Dart (package:image), run off the UI thread (compute).

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The copy's long side, at most.
const receiptMaxSide = 1600;

/// The copy's JPEG quality.
const receiptQuality = 80;

/// Refused: not an image this build can read, or a copy that would keep
/// metadata (never kept).
class ReceiptPhotoRefused implements Exception {
  const ReceiptPhotoRefused(this.why);
  final String why;
  @override
  String toString() => 'ReceiptPhotoRefused($why)';
}

/// The copy of [input], as described above. A [ReceiptPhotoRefused] when it
/// can't be read, or if its bytes would carry any metadata segment.
Uint8List compressReceipt(Uint8List input) {
  final decoded = img.decodeImage(input);
  if (decoded == null) throw const ReceiptPhotoRefused('not an image');
  var image = img.bakeOrientation(decoded);
  final long = math.max(image.width, image.height);
  if (long > receiptMaxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: receiptMaxSide, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: receiptMaxSide, interpolation: img.Interpolation.average);
  }
  // Nothing of the original's metadata goes on: the encoder writes EXIF, an
  // ICC profile or text only from these.
  image
    ..exif = img.ExifData()
    ..iccProfile = null
    ..textData = null;
  final jpeg = img.encodeJpg(image, quality: receiptQuality, chroma: img.JpegChroma.yuv420);
  if (jpegMetadataSegments(jpeg).isNotEmpty) throw const ReceiptPhotoRefused('metadata');
  return jpeg;
}

/// The metadata segments in the JPEG [bytes], by marker: APP1 to APP15
/// (EXIF, XMP, ICC, maker data…) and COM. APP0 (JFIF: the format's own
/// header, no metadata) isn't one. Read up to the image data; a file that
/// isn't a JPEG counts as one segment ("not a JPEG"), so it's never kept.
///
/// It checks the app's saved copy, never a phone's original: the copy is
/// encoded here, so its headers all come before the image data and it ends
/// at the end of its image (tested), while an original can carry blocks
/// after that, which this doesn't read and which never reach the copy.
List<String> jpegMetadataSegments(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return ['not a JPEG'];
  final found = <String>[];
  var i = 2;
  while (i + 2 <= bytes.length) {
    if (bytes[i] != 0xFF) return [...found, 'not a JPEG'];
    final marker = bytes[i + 1];
    // Start of scan or end of image: no more headers.
    if (marker == 0xDA || marker == 0xD9) return found;
    if (i + 4 > bytes.length) break;
    // Markers without a length.
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) || marker == 0xFF) {
      i += marker == 0xFF ? 1 : 2;
      continue;
    }
    final length = (bytes[i + 2] << 8) | bytes[i + 3];
    if (length < 2) return [...found, 'not a JPEG'];
    if (marker >= 0xE1 && marker <= 0xEF) found.add('APP${marker - 0xE0}');
    if (marker == 0xFE) found.add('COM');
    i += 2 + length;
  }
  return [...found, 'not a JPEG'];
}
