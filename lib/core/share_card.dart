import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// What a share card (the year in review's, a reached goal's) reaches
/// outside the app: the picture made of the card, the share sheet and the
/// cache folder. Tests swap them ([current]).
class ShareCardHooks {
  const ShareCardHooks({
    this.render = renderShareCard,
    this.share = _shareSheet,
    this.cache = getTemporaryDirectory,
  });

  static ShareCardHooks _current = const ShareCardHooks();

  /// What the share cards use.
  static ShareCardHooks get current => _current;

  /// A test's own; it puts the default back after.
  @visibleForTesting
  static set current(ShareCardHooks hooks) => _current = hooks;

  /// The card as PNG bytes.
  final Future<List<int>> Function(RenderRepaintBoundary card) render;
  final Future<void> Function(XFile file) share;
  final Future<Directory> Function() cache;
}

/// [card] as a PNG, made on the phone: what it shows on screen, three
/// pixels to the dp, so it's crisp wherever it goes. Nothing but what's
/// drawn: no metadata, no location.
Future<List<int>> renderShareCard(RenderRepaintBoundary card) async {
  final image = await card.toImage(pixelRatio: 3);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('the share card did not encode');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
  }
}

Future<void> _shareSheet(XFile file) =>
    SharePlus.instance.share(ShareParams(files: [file]));

/// [card] through the share sheet, as Export shares its file: the PNG alone
/// (no subject, no text), [fileName] in the cache's export folder, deleted
/// once the sheet returns (and swept at each start with the others:
/// me_actions.dart).
Future<void> shareCard(
  RenderRepaintBoundary card, {
  required String fileName,
  ShareCardHooks? hooks,
}) async {
  final use = hooks ?? ShareCardHooks.current;
  final png = await use.render(card);
  final root = await use.cache();
  final folder = Directory('${root.path}/export');
  await folder.create(recursive: true);
  final file = File('${folder.path}/$fileName');
  await file.writeAsBytes(png, flush: true);
  try {
    await use.share(XFile(file.path, mimeType: 'image/png'));
  } finally {
    if (await file.exists()) await file.delete();
  }
}
