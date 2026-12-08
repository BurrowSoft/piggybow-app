// The home-screen widget's store on the phone, as the app reaches it: kept
// apart from widget_sync.dart so the app's services (which hand it to
// Delete everything) don't import the sync, which imports them (#213).

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/device.dart' show settingsChannel;

/// Where the snapshot goes: the widget's own store on the phone.
abstract interface class WidgetBridge {
  /// Hands over [snapshotJson] (widget_snapshot.dart's map, as JSON).
  Future<void> update(String snapshotJson);

  /// Takes away what the widget keeps (Delete everything, F-WG-1).
  Future<void> clear();
}

/// The widget, through the app's settings channel: Android's, and the
/// iPhone's (WidgetKit). On other platforms it does nothing, and a build
/// whose side has no widget (or an iPhone build whose side doesn't answer
/// yet) is read as having none.
class ChannelWidgetBridge implements WidgetBridge {
  const ChannelWidgetBridge();

  /// The settings channel's method that stores and draws a snapshot.
  static const method = 'updateWidget';

  /// The phones with a widget: Android's, and the iPhone's (WidgetKit).
  static bool get hasWidget =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// The settings channel's method that takes away what the widget keeps
  /// (PiggybowActivity.kt; on an iPhone, the App Group's widget/ from 39-3).
  static const clearMethod = 'clearWidget';

  /// Takes away what the widget keeps (Delete everything, F-WG-1), on every
  /// platform: Android deletes the widget's store and draws every widget
  /// again; an iPhone answers from 39-3 (until then no handler, so nothing
  /// to clear).
  @override
  Future<void> clear() async {
    try {
      await const MethodChannel(
        settingsChannel,
      ).invokeMethod<void>(clearMethod);
    } on MissingPluginException {
      // No handler on this build's side: nothing to clear.
    }
  }

  @override
  Future<void> update(String snapshotJson) async {
    if (!hasWidget) return;
    try {
      await const MethodChannel(
        settingsChannel,
      ).invokeMethod<void>(method, snapshotJson);
    } on MissingPluginException {
      // No widget on this build's side: an Android build without one, or an
      // iPhone build whose side doesn't answer yet.
    }
  }
}
