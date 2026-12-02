// Feature 44: the app icon, one of four pigs (Plus). Not built yet: the API
// the tests are written against, doing nothing.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/local_prefs.dart';
import '../plus/plus_entitlement.dart';

const appIconMethod = 'appIcon';
const setAppIconMethod = 'setAppIcon';

enum AppIcon { happy, calm, delighted, sleepy }

AppIcon? appIconByName(String? name) => null;

AppIcon appliedIcon(AppIcon? chosen, {required bool plusActive}) => AppIcon.happy;

abstract interface class AppIconPlatform {
  Future<AppIcon?> current();
  Future<void> set(AppIcon icon);
  bool get waitsForBackground;
}

class ChannelAppIconPlatform implements AppIconPlatform {
  ChannelAppIconPlatform({TargetPlatform? platform});

  @override
  bool get waitsForBackground => true;

  @override
  Future<AppIcon?> current() async => null;

  @override
  Future<void> set(AppIcon icon) async {}
}

class AppIconKeeper {
  AppIconKeeper({required this.platform, required this.chosen, required this.plusActive});

  final AppIconPlatform platform;
  final AppIcon? Function() chosen;
  final bool Function() plusActive;

  Future<void> sync({required bool leaving}) async {}
}

AppIconKeeper? appIconKeeper({
  required AppIconPlatform? platform,
  required LocalPrefs prefs,
  required PlusEntitlement? plus,
}) => null;
