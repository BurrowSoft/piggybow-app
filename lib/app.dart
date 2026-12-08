import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'core/app_config.dart';
import 'core/focus_ring.dart';
import 'core/services.dart';
import 'core/system_bars.dart';
import 'features/app_icon/app_icon.dart';
import 'features/lock/lock_screen.dart';
import 'features/reminder/reminder_sync.dart';
import 'features/repeat/repeat_catch_up.dart';
import 'features/widget/widget_sync.dart';
import 'l10n/gen/app_localizations.dart';
import 'pig/outfit_season_keeper.dart';
import 'pig/pig_outfit.dart';
import 'session/app_session.dart';
import 'session/session_scope.dart';
import 'theme/palettes.dart';
import 'theme/theme.dart';

class PiggybowApp extends StatelessWidget {
  const PiggybowApp({
    super.key,
    required this.config,
    required this.session,
    required this.router,
    required this.services,
  });

  final AppConfig config;
  final AppSession session;
  final GoRouter router;
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return ConfigScope(
      config: config,
      child: ServicesScope(
        services: services,
        child: SessionScope(
          session: session,
          child: RepeatCatchUp(
            services: services,
            child: ReminderSync(
              session: session,
              services: services,
              // The app icon (feature 44), kept the applied one.
              child: AppIconSync(
                keeper: appIconKeeper(
                  platform: services.appIcons,
                  prefs: session.prefs,
                  plus: services.plus,
                ),
                plus: services.plus,
                child: ListenableBuilder(
                // Plus too: a theme shows only while Plus is active; and the
                // day: an outfit in its season (feature 46).
                listenable: Listenable.merge([
                  session,
                  services.localDay,
                  if (services.plus != null) services.plus!,
                ]),
                builder: (context, _) => MaterialApp.router(
                  onGenerateTitle: (context) =>
                      AppLocalizations.of(context).appName,
                  debugShowCheckedModeBanner: false,
                  scrollBehavior: const AppScrollBehavior(),
                  theme: buildTheme(
                    Brightness.light,
                    disableAnimations: config.disableAnimations,
                    plusPalette: _palette,
                  ),
                  darkTheme: buildTheme(
                    Brightness.dark,
                    disableAnimations: config.disableAnimations,
                    plusPalette: _palette,
                  ),
                  // The user's choice, else the device language if shipped,
                  // else English (v0.1 ships English only).
                  locale: session.locale,
                  // Me → Appearance, this device only.
                  themeMode: session.themeMode,
                  supportedLocales: AppLocalizations.supportedLocales,
                  localizationsDelegates: AppLocalizations.localizationsDelegates,
                  routerConfig: router,
                  // See-through status and navigation bars over every page (the
                  // lock screen too); the lock screen and the app-switcher cover.
                  // The home-screen widget kept in step, in builds with Plus.
                  // Focus shown or not, in the theme: the theme ring follows
                  // a touch on the control holding the focus (KR-6t).
                  builder: (context, child) => FocusShownTheme(
                  child: WidgetSync(
                    enabled: config.plusEnabled,
                    session: session,
                    services: services,
                    plusActive: PlusActive(services.plus),
                    child: PageSystemBars(
                      child: LockGate(
                        lock: services.appLock,
                        session: session,
                        // The pig's outfit (feature 46), for every pig in
                        // the app, its routes and sheets; and the Santa hat
                        // quietly off when its season ends.
                        child: OutfitSeasonKeeper(
                          session: session,
                          services: services,
                          child: PigOutfitScope(
                            outfit: wornOutfit(
                              session.chosenOutfit,
                              plusActive: services.plus?.active ?? false,
                              today: services.localDay.today,
                            ),
                            child: child!,
                          ),
                        ),
                      ),
                    ),
                  ),
                  ),
                ),
              ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Me → Theme's choice while Plus is active (the live entitlement, never
  /// the stored choice alone); Strawberry otherwise, and in a build without
  /// Plus.
  PlusPalette? get _palette => appliedPalette(
    session.chosenPalette,
    plusActive: services.plus?.active ?? false,
  );
}
