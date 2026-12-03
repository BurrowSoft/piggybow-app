import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider/path_provider.dart' show getApplicationSupportDirectory;
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app.dart';
import 'core/app_config.dart';
import 'core/app_lock.dart';
import 'core/backup.dart';
import 'core/clock.dart';
import 'core/device.dart';
import 'core/file_secret_store.dart';
import 'core/launch_actions.dart';
import 'core/local_day.dart';
import 'core/local_prefs.dart';
import 'core/sentry_setup.dart';
import 'core/services.dart';
import 'core/startup_trace.dart';
import 'core/system_bars.dart';
import 'data/device_backend.dart';
import 'features/app_icon/app_icon.dart';
import 'features/me/me_actions.dart';
import 'features/onboarding/onboarding_screens.dart';
import 'features/pig/pig_view.dart';
import 'features/plus/iap_plus_store.dart';
import 'features/plus/plus_entitlement.dart';
import 'features/plus/rows_plus_store.dart';
import 'features/rating/rating_prompt.dart';
import 'features/reminder/reminder_scheduler.dart';
import 'features/start/journal_too_new_app.dart';
import 'fixtures/launch_fixture.dart';
import 'journal/draft_restore.dart';
import 'journal/journal_store.dart';
import 'journal/receipt_picker.dart';
import 'l10n/gen/app_localizations.dart';
import 'money/currency.dart';
import 'router.dart';
import 'session/app_session.dart';
import 'tips/pig_tips.dart';
import 'tips/tip_request.dart';
import 'tips/tips_endpoint.dart';
import 'tips/tips_http.dart';
import 'tips/tips_http_ios.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Behind the system bars on every Android version (Android 15+ already
  // draws the app there): no black strip under the gesture handle.
  unawaited(enableEdgeToEdge());
  final config = AppConfig.fromEnvironment();
  const device = PlatformDeviceContext();

  // The start-up steps don't depend on each other: start them all, then
  // wait (cold start = the slowest step, not the sum). Every region's date
  // symbols, so dates follow the device region.
  final dates = initializeDateFormatting();
  // The pigs, decoded before the first frame: Home's pig is never late.
  final pigsLoad = precachePigs();
  // An export lives only while it is shared: none is left from before.
  unawaited(sweepExports().then((_) {}, onError: (Object _) {}));
  final prefsLoad = SharedLocalPrefs.load();
  final timeZoneLoad = device.timeZone();
  // Android 7 can't draw dark navigation-bar icons: its bar stays dark.
  final sdkLoad = readAndroidSdk();
  // Where the lock and pig tips keep their secrets: Android's keystore,
  // which an uninstall clears; on an iPhone, whose keychain keeps an app's
  // items after it's gone, protected files in the app's own folder.
  SecretStore secretFiles(String name, FileProtection protection) => Platform.isIOS
      ? FileSecretStore.inside(getApplicationSupportDirectory, name, protection: protection)
      : const KeystoreSecretStore();
  // Read before the first frame: a cold start with the lock on must never
  // render the app unlocked.
  final appLock = config.appLockEnabled
      ? AppLock(
          store: secretFiles('lock', FileProtection.complete),
          biometrics: DeviceBiometrics(),
          firstRun: const PrefsFirstRunMarker(),
          mirror: const PrefsLockMirror(),
        )
      : null;
  // Staging only, compiled out of store builds (kLaunchFixtures is a
  // constant): a launch fixture for the on-device flows, from the "route"
  // extra "/fixture/<id>". It brings its own clock, frozen at its now.
  LaunchFixture? fixture;
  if (kLaunchFixtures) {
    fixture = await launchFixtureFor(
      WidgetsBinding.instance.platformDispatcher.defaultRouteName,
      cases: () => rootBundle.loadString(fixtureCasesAsset),
    );
  }
  // FAKE_NOW pins the time in staging test builds (ignored in prod).
  final clock = fixture?.clock ?? Clock(fixed: config.fakeNow);
  // iPhone: the journal is in no backup, but the prefs are.
  // Whether its file is there is read before the journal opens and makes
  // it; a start without it forgets the prefs a backup brought back (below).
  final journalMissing = defaultTargetPlatform == TargetPlatform.iOS
      ? JournalStore.missingHere()
      : Future.value(false);
  // A journal written by a newer Piggybow, in a later format, is never
  // opened (null): the app asks for an update instead. Handled from the
  // start, so it never surfaces as an uncaught error while the rest loads.
  final journalLoad = journalMissing
      .then((_) => JournalStore.open(clock: clock))
      .then<JournalStore?>(
        (journal) => journal,
        onError: (Object error, StackTrace stack) => error is JournalTooNew
            ? null
            : Error.throwWithStackTrace(error, stack),
      );
  // "Today" follows the phone's own time zone, read now and on every resume.
  final localDay = LocalDay(clock: clock, device: device);
  final dayLoad = localDay.refresh();
  AppLifecycleListener(onResume: () => unawaited(localDay.refresh()));

  StartupTrace.mark('prefs');
  final prefs = await prefsLoad;
  // Before anything reads them: never "set up already" over no journal.
  await forgetPrefsWithoutJournal(
    journalMissing: await journalMissing,
    prefs: prefs,
    platform: defaultTargetPlatform,
  );
  navIconsCanBeDark = navIconsCanBeDarkOn(await sdkLoad);
  // v0.1 runs on the phone only: no account, no server.
  StartupTrace.mark('backend');
  final backend = await DeviceBackend.open(
    prefs: prefs,
    timeZone: await timeZoneLoad,
    country: device.countryCode,
  );
  final lockLoad = appLock?.load();

  final session = AppSession(
    auth: backend,
    account: backend,
    prefs: prefs,
    device: device,
    anonStart: true,
    clock: clock,
    shippedLocales: config.shippedLocaleCodes(
      AppLocalizations.supportedLocales.map((l) => l.languageCode),
    ),
  );
  unawaited(session.restore());
  // The phone's language can change while the app runs (Android's per-app
  // setting too): the app's follows it (decision 97).
  WidgetsBinding.instance.addObserver(_LocaleFollower(session));

  StartupTrace.mark('dates');
  await dates;
  // Still before the first real screen: the app never renders unlocked.
  StartupTrace.mark('lock');
  if (lockLoad != null) await lockLoad;

  StartupTrace.mark('journal');
  await dayLoad;
  final journal = await journalLoad;
  if (journal == null) {
    runApp(
      JournalTooNewApp(locale: session.locale, themeMode: session.themeMode),
    );
    return;
  }
  if (fixture != null) {
    // Nothing is written unless the fixture's today is the phone's and the
    // journal is blank.
    final problem =
        fixture.check(localDay.todayWire) ?? await fixture.write(journal);
    if (problem != null) {
      runApp(FixtureErrorApp(problem));
      return;
    }
    // The pig's name is the phone's setting, not the journal's.
    if (fixture.pigName case final name?) await prefs.setPigName(name);
  }
  // Until onboarding asks, the journal's currency is the phone's (else USD).
  if (await journal.currency() == null) {
    await journal.setCurrency(
      defaultCurrency(
        WidgetsBinding.instance.platformDispatcher.locale.toString(),
      ),
    );
  }

  StartupTrace.mark('services');
  // Piggybow Plus (decision 79), only where PLUS_ENABLED is on (never in a
  // release build: AppConfig). The rows' fake store needs PLUS_FAKE_STORE
  // too, on a debug build of staging; PLUS_ROWS_OWNED makes it own Plus.
  final plusStore = !config.plusEnabled
      ? null
      : config.plusFakeStore
      ? RowsPlusStore(ownsPlus: config.plusRowsOwned)
      : platformPlusStore();
  final plus = plusStore == null
      ? null
      : PlusEntitlement(store: plusStore, hint: FilePlusHint(), clock: clock);
  // Pig tips, only where AI_TIPS_ENABLED is on and a tips project (or, in a
  // staging debug build, the tester's mock) is set. Nothing is sent until
  // the person turns them on.
  final tipsEndpoint = config.aiTipsEnabled ? TipsEndpoint.fromConfig(config) : null;
  final pigTips = tipsEndpoint == null
      ? null
      : PigTipsService(
          enabled: config.aiTipsEnabled,
          endpoint: tipsEndpoint,
          // Apple's URLSession on iPhone, dart:io's client elsewhere. An iPhone
          // build reads Platform.isIOS as a constant: the other isn't built in.
          http: Platform.isIOS ? CupertinoTipsHttp() : IoTipsHttp(),
          store: secretFiles('tips', FileProtection.completeUntilFirstUserAuthentication),
          clock: clock,
          language: () => session.locale.languageCode,
          requestFor: (todayWire) => tipRequestFor(journal, todayWire),
          recordConsents: session.account.recordConsents,
        );
  // From the home-screen widget, the lock screen always comes first.
  final launchActions = PlatformLaunchActions(onFromWidget: () => appLock?.lockNow());
  final services = AppServices(
    clock: clock,
    localDay: localDay,
    journal: journal,
    // The reminder's "Add a spend" goes the shortcut's way.
    reminders: PlatformReminderScheduler(onAddSpend: launchActions.askAddSpend),
    notifications: const PlatformNotificationPermission(),
    launchActions: launchActions,
    appLock: appLock,
    plus: plus,
    // The app icon choice is Plus's: a build without Plus never switches it.
    appIcons: plus == null ? null : ChannelAppIconPlatform(),
    pigTips: pigTips,
    // The store's rating prompt: two dates in the prefs, and the OS's own
    // dialog.
    rating: RatingPrompt(
      prefs: prefs,
      clock: clock,
      localDay: localDay,
      lock: appLock,
    ),
    receiptPicker: ReceiptPicker(),
    onboarded: await onboardedAtStart(journal),
  );
  // The first run that lacks it keeps the day the app was first seen.
  unawaited(services.rating.noteFirstSeen());
  // The entry sheet a photo pick left when Android closed the app, with the
  // camera's photo, for HomeShell to open again (behind the lock when it's
  // on); then what the photo picker left goes, as at every start.
  unawaited(
    restoreDraft(journal: services.journal, picker: services.receiptPicker)
        .then((draft) => services.pendingDraft.value = draft),
  );
  // Whether tips are on, and what's still to send: at launch and on every
  // resume.
  if (pigTips != null) {
    unawaited(pigTips.load());
    AppLifecycleListener(onResume: () => unawaited(pigTips.resumePending()));
  }
  // The store's answer at launch and on every resume (the launch hint
  // shows Plus until it comes).
  if (plus != null) {
    unawaited(plus.start());
    AppLifecycleListener(onResume: () => unawaited(plus.refresh()));
  }
  // A reminder tapped, or the start it made, opens the Add sheet.
  unawaited(services.reminders.listen());
  // So does the home-screen shortcut, "Add a spend" (on Home, on Spent),
  // and the reminder's own "Add a spend".
  unawaited(services.launchActions.listen());
  // The pig's reaction to an Add, and a milestone reached (feature 31), last
  // until the app goes to the background.
  AppLifecycleListener(
    onHide: () {
      services.lastAdd.value = null;
      services.lastMilestone.value = null;
      services.lastChallengeDone.value = null;
    },
  );

  Widget app(List<NavigatorObserver> observers) => PiggybowApp(
    config: config,
    session: session,
    services: services,
    router: buildRouter(
      session: session,
      observers: observers,
      onboarded: services.onboarded,
    ),
  );

  // Without a DSN (dev, CI, tests, and v0.1 so far) Sentry stays off entirely.
  // kSentryBuilt is a compile-time constant: a build without a DSN never
  // reaches Sentry's code, so it's left out of the binary.
  await pigsLoad;
  StartupTrace.mark('run-app');
  if (kSentryBuilt) {
    if (config.sentryDsn.isNotEmpty) {
      await SentryFlutter.init(
        (options) => configureSentry(options, config),
        appRunner: () => runApp(app([piggybowNavigatorObserver()])),
      );
      StartupTrace.mark('running');
      return;
    }
  }
  runApp(app(const []));
  StartupTrace.mark('running');
}

/// Tells the session when the phone's language changes.
class _LocaleFollower with WidgetsBindingObserver {
  _LocaleFollower(this.session);

  final AppSession session;

  @override
  void didChangeLocales(List<Locale>? locales) => session.deviceLocaleChanged();
}
