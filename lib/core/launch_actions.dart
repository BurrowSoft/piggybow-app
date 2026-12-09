import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;

import 'device.dart';

/// How long Siri's Add stays good, from Siri's question to the app on
/// screen. Siri normally opens the app within seconds. Before iOS 16.4 it
/// hands the Add over without opening the app, so it can wait for the next
/// time the person opens it, possibly hours later: once older than this, it
/// opens nothing (no sheet, no move to Home).
const voiceAddFreshFor = Duration(minutes: 10);

/// The home-screen shortcut and widget (Android), and Siri's "Add a spend
/// in Piggybow" (iOS, AddSpendIntent.swift): "Add a spend" starts the app,
/// or brings it back, with an action PiggybowActivity.kt (or AppDelegate.swift)
/// keeps until Flutter takes it; Siri's comes with the amount said. The shell answers it with Home and the Add sheet on
/// Spent. From the widget (its "+" or the widget itself), the app lock, if
/// on, comes back first. The daily reminder's "Add a spend" (both phones)
/// comes the same way, through [askAddSpend].
abstract class LaunchActions {
  /// An "Add a spend" not yet answered.
  ValueListenable<bool> get addSpendPending;

  /// Answers it: true once per use of the shortcut. False for Siri's Add
  /// once it's older than [voiceAddFreshFor]: that one is dropped, amount
  /// and all.
  bool takeAddSpend();

  /// The amount said with "Add a spend" by voice, as said (text), taken
  /// once with it; null when none was said, or the Add came another way.
  String? takeAddSpendAmount();

  /// An "Add a spend" from inside the app: the reminder's action, tapped
  /// or started from. Answered as the shortcut's is.
  void askAddSpend();

  /// Reads the action the app was started with, and hears later ones.
  Future<void> listen();
}

class PlatformLaunchActions implements LaunchActions {
  PlatformLaunchActions({this.onFromWidget, DateTime Function()? phoneNow}) : _phoneNow = phoneNow ?? _realNow;

  /// The app opened from the home-screen widget, or by Siri: main.dart
  /// locks the app lock now, so the lock screen always comes first.
  final VoidCallback? onFromWidget;

  final _addSpend = ValueNotifier<bool>(false);

  /// The amount said with Siri's Add, until taken with it.
  String? _said;

  /// When Siri's Add was asked (the phone's clock, from AddSpendIntent.swift),
  /// until taken with it; null for every other Add.
  DateTime? _askedAt;

  /// The phone's real time, to set against [_askedAt], which iOS stamped
  /// with it. Never the app's Clock: FAKE_NOW pins that one to the
  /// journal's day, not to the phone's.
  final DateTime Function() _phoneNow;

  static DateTime _realNow() => DateTime.now().toUtc();

  @override
  ValueListenable<bool> get addSpendPending => _addSpend;

  @override
  bool takeAddSpend() {
    if (!_addSpend.value) return false;
    _addSpend.value = false;
    final at = _askedAt;
    _askedAt = null;
    if (at != null && _phoneNow().difference(at) > voiceAddFreshFor) {
      _said = null;
      return false;
    }
    return true;
  }

  @override
  String? takeAddSpendAmount() {
    final said = _said;
    _said = null;
    return said;
  }

  @override
  void askAddSpend() {
    _said = null;
    _askedAt = null;
    _addSpend.value = true;
  }

  @override
  Future<void> listen() async {
    const channel = MethodChannel(settingsChannel);
    // The app already open: MainActivity says one is waiting.
    channel.setMethodCallHandler((call) async {
      if (call.method == launchActionMethod) await _take(channel);
    });
    // The app started from the shortcut.
    await _take(channel);
  }

  Future<void> _take(MethodChannel channel) async {
    try {
      final action = await channel.invokeMethod<String>(takeLaunchActionMethod);
      if (action == widgetAddSpendAction || action == widgetOpenAction || action == voiceAddSpendAction) {
        onFromWidget?.call();
      }
      if (action == addSpendAction || action == widgetAddSpendAction || action == voiceAddSpendAction) {
        // The amount first: the shell answers the Add as soon as it's asked.
        _said = action == voiceAddSpendAction ? await _amountSaid(channel) : null;
        _askedAt = action == voiceAddSpendAction ? await _askedAtOf(channel) : null;
        _addSpend.value = true;
      }
    } on Object {
      // Nothing to read where there's nothing to take (a test, an old build).
    }
  }

  /// When Siri's Add was asked; null if the phone doesn't say (an older
  /// build), which counts as fresh.
  Future<DateTime?> _askedAtOf(MethodChannel channel) async {
    try {
      final ms = await channel.invokeMethod<int>(takeLaunchAskedAtMethod);
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    } on Object {
      return null;
    }
  }

  /// The amount said with Siri's Add, as said (text); null if none.
  Future<String?> _amountSaid(MethodChannel channel) async {
    try {
      return await channel.invokeMethod<String>(takeLaunchAmountMethod);
    } on Object {
      return null;
    }
  }
}
