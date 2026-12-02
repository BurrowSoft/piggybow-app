// Feature 44: the app icon, one of four pigs (Plus). Happy is today's icon and
// the default, always free; calm, delighted and sleepy are Plus. The choice is
// this phone's (LocalPrefs, never in a backup), and the phone shows the chosen
// icon only while Plus is active.
//
// Android switches launcher aliases (PiggybowActivity.kt), which some launchers
// answer by closing the app or dropping its home-screen icon: so the switch is
// made only as the app goes to the background, never under the person's
// finger. iOS asks the system, which shows its own alert: so it switches at
// once, while the app is in front.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart';

import '../../core/device.dart' show settingsChannel;
import '../../core/local_prefs.dart';
import '../plus/plus_entitlement.dart';

/// The channel's two methods for the icon (PiggybowActivity.kt and
/// AppDelegate.swift answer them; tests check all three use these names).
const appIconMethod = 'appIcon';
const setAppIconMethod = 'setAppIcon';

enum AppIcon { happy, calm, delighted, sleepy }

/// [name] as an icon; null for anything else (nothing chosen, or a name an
/// older build doesn't know).
AppIcon? appIconByName(String? name) => AppIcon.values.where((i) => i.name == name).firstOrNull;

/// The icon the phone shows: the chosen one while Plus is active, happy
/// otherwise. Happy needs no Plus.
AppIcon appliedIcon(AppIcon? chosen, {required bool plusActive}) =>
    plusActive ? chosen ?? AppIcon.happy : AppIcon.happy;

/// The phone's side: which icon is on, and switching it.
abstract interface class AppIconPlatform {
  /// The icon on now; null where there's none to read (a test, a build
  /// without the switch) or the call fails.
  Future<AppIcon?> current();

  /// Switches to [icon]. A failure is quiet: the next sync tries again.
  Future<void> set(AppIcon icon);

  /// Whether a switch waits for the app to go to the background (Android:
  /// the launcher may close the app) or happens at once (iOS: the system
  /// shows its own alert, so the app must be in front).
  bool get waitsForBackground;
}

class ChannelAppIconPlatform implements AppIconPlatform {
  ChannelAppIconPlatform({TargetPlatform? platform}) : _platform = platform ?? defaultTargetPlatform;

  final TargetPlatform _platform;
  static const _channel = MethodChannel(settingsChannel);

  @override
  bool get waitsForBackground => _platform == TargetPlatform.android;

  @override
  Future<AppIcon?> current() async {
    try {
      return appIconByName(await _channel.invokeMethod<String>(appIconMethod));
    } on Object {
      return null;
    }
  }

  @override
  Future<void> set(AppIcon icon) async {
    try {
      await _channel.invokeMethod<void>(setAppIconMethod, icon.name);
    } on Object {
      // Nothing switched: the next sync tries again.
    }
  }
}

/// Keeps the phone's icon the applied one ([appliedIcon]): it switches only
/// when they differ, so a start with nothing to change does nothing, a
/// lapsed Plus brings happy back once, and a reinstall starts on happy (the
/// manifest's own).
class AppIconKeeper {
  AppIconKeeper({
    required this.platform,
    required this.chosen,
    required this.plusActive,
  });

  final AppIconPlatform platform;
  final AppIcon? Function() chosen;
  final bool Function() plusActive;

  bool _busy = false;

  /// Switches if the applied icon isn't the one on. [leaving]: the app is
  /// going to the background, the only time Android switches.
  Future<void> sync({required bool leaving}) async {
    if (platform.waitsForBackground && !leaving) return;
    if (_busy) return;
    _busy = true;
    try {
      final want = appliedIcon(chosen(), plusActive: plusActive());
      final on = await platform.current();
      if (on != null && on != want) await platform.set(want);
    } finally {
      _busy = false;
    }
  }
}

/// The keeper for this phone: [platform]'s switch, the choice in [prefs],
/// and whether [plus] is active. Null without a switch or without Plus.
AppIconKeeper? appIconKeeper({
  required AppIconPlatform? platform,
  required LocalPrefs prefs,
  required PlusEntitlement? plus,
}) => platform == null || plus == null
    ? null
    : AppIconKeeper(
        platform: platform,
        chosen: () => appIconByName(prefs.appIcon),
        plusActive: () => plus.active,
      );

/// Runs [keeper] over the app's life: as it goes to the background, and (for
/// a platform that switches at once) at start and when Plus changes.
class AppIconSync extends StatefulWidget {
  const AppIconSync({
    super.key,
    required this.keeper,
    required this.plus,
    required this.child,
  });

  final AppIconKeeper? keeper;

  /// Notifies when Plus starts or ends.
  final Listenable? plus;
  final Widget child;

  @override
  State<AppIconSync> createState() => _AppIconSyncState();
}

class _AppIconSyncState extends State<AppIconSync> {
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    final keeper = widget.keeper;
    if (keeper == null) return;
    _lifecycle = AppLifecycleListener(onHide: () => keeper.sync(leaving: true));
    widget.plus?.addListener(_onPlus);
    keeper.sync(leaving: false);
  }

  void _onPlus() => widget.keeper?.sync(leaving: false);

  @override
  void dispose() {
    widget.plus?.removeListener(_onPlus);
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
