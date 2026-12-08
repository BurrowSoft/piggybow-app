// Feature 43: an entry's receipt photo, full screen: pinch to zoom, and
// Close. The bytes are the app's copy (no metadata), read from the journal.

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/semantics_id.dart';
import '../../l10n/gen/app_localizations.dart';

/// Opens [jpeg] full screen, over everything.
Future<void> showReceiptPhoto(BuildContext context, Uint8List jpeg) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => ReceiptViewer(jpeg: jpeg)),
    );

class ReceiptViewer extends StatelessWidget {
  const ReceiptViewer({super.key, required this.jpeg});

  final Uint8List jpeg;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return TestId.container(
      'receipt-viewer',
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 5,
                // The thumbnail that opened it already said what it is; here
                // a screen reader goes to Close.
                child: Center(
                  child: Image.memory(jpeg, fit: BoxFit.contain, gaplessPlayback: true, excludeFromSemantics: true),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: AlignmentDirectional.topEnd,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: TestId(
                    'receipt-viewer-close',
                    button: true,
                    child: IconButton.filledTonal(
                      tooltip: l10n.entryPhotoClose,
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
