import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:piggybow/features/app_icon/app_icon.dart' show AppIconPlatform;
import 'package:piggybow/app.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/core/device.dart';
import 'package:piggybow/core/launch_actions.dart';
import 'package:piggybow/core/local_day.dart';
import 'package:piggybow/core/local_prefs.dart';
import 'package:piggybow/core/policy.dart';
import 'package:piggybow/core/services.dart';
import 'package:piggybow/data/device_backend.dart';
import 'package:piggybow/data/models.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/rating/rating_prompt.dart';
import 'package:piggybow/features/reminder/reminder_plan.dart';
import 'package:piggybow/features/reminder/reminder_scheduler.dart';
import 'package:piggybow/features/widget/widget_sync.dart';
import 'package:piggybow/journal/entry_draft.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/journal/receipt_photos.dart';
import 'package:piggybow/journal/receipt_picker.dart';
import 'package:piggybow/router.dart';
import 'package:piggybow/session/app_session.dart';
import 'package:piggybow/tips/pig_tips.dart';
import 'package:sembast/sembast.dart' show disableSembastCooperator;

class FakeDevice implements DeviceContext {
  FakeDevice({
    this.languageCode = 'en',
    this.countryCode = 'TH',
    this.localeName = 'en_US',
  });

  @override
  final String languageCode;

  @override
  final String? countryCode;

  @override
  final String localeName;

  @override
  Future<String> timeZone() async => 'Asia/Bangkok';
}

/// The home-screen shortcut, as PiggybowActivity would hand it over.
class FakeLaunchActions implements LaunchActions {
  /// "Add a spend" used and not yet answered; a test uses it with [use].
  @override
  final ValueNotifier<bool> addSpendPending = ValueNotifier<bool>(false);

  /// "Add a spend" used (or the app started from it): no amount said.
  void use() => _ask(null);

  @override
  bool takeAddSpend() {
    if (!addSpendPending.value) return false;
    addSpendPending.value = false;
    return true;
  }

  /// Siri's "Add a spend", with the amount the person said ([said]; null:
  /// none). Taken once with the Add.
  void useVoice(String? said) => _ask(said);

  /// The amount first: the shell answers the Add as soon as it's asked.
  void _ask(String? said) {
    _said = said;
    addSpendPending.value = true;
  }

  String? _said;

  @override
  String? takeAddSpendAmount() {
    final said = _said;
    _said = null;
    return said;
  }

  /// The reminder's "Add a spend": the same as the shortcut's.
  @override
  void askAddSpend() => use();

  @override
  Future<void> listen() async {}
}

/// The reminders as the phone would hold them.
class FakeReminderScheduler implements ReminderScheduler {
  /// What is scheduled now (empty after a cancel).
  List<PlannedReminder> scheduled = const [];
  ReminderCopy? copy;
  int replaces = 0;
  int cancels = 0;

  /// A reminder tapped and not yet answered; a test taps one with [tap].
  @override
  final ValueNotifier<bool> tapPending = ValueNotifier<bool>(false);

  /// A reminder tapped (or the app started from one).
  void tap() {
    tapPending.value = true;
  }

  @override
  bool takeTap() {
    if (!tapPending.value) return false;
    tapPending.value = false;
    return true;
  }

  @override
  Future<void> listen() async {}

  @override
  Future<void> replaceAll(List<PlannedReminder> plan, ReminderCopy copy) async {
    replaces++;
    scheduled = List.of(plan);
    this.copy = copy;
  }

  /// Makes [cancelAll] fail (a wipe step that fails).
  bool failCancel = false;

  @override
  Future<void> cancelAll() async {
    if (failCancel) throw StateError('no notifications service');
    cancels++;
    scheduled = const [];
  }
}

class FakeNotifications implements NotificationPermission {
  int requests = 0;

  /// How many times Me opened the phone's notification settings.
  int settingsOpened = 0;

  @override
  Future<void> openSettings() async => settingsOpened++;
  bool grant = true;

  /// Whether notifications are allowed now (a granted request sets it).
  bool enabled = true;

  @override
  Future<bool> granted() async => enabled;

  @override
  Future<bool> request() async {
    requests++;
    enabled = grant;
    return grant;
  }
}

/// The consents at the current versions (none is required in v0.1).
const currentConsents = [
  ConsentItem(ConsentKind.privacy, PolicyVersions.privacy),
  ConsentItem(ConsentKind.terms, PolicyVersions.terms),
  ConsentItem(ConsentKind.age18, PolicyVersions.age18),
];

/// Everything a widget test needs to drive the app, started as main() does:
/// the device account (made on the first start), the session, the router.
class TestApp {
  TestApp({
    String deviceLanguage = 'en',
    String? deviceCountry = 'TH',
    String deviceLocaleName = 'en_US',
    String? chosenLocale,
    String? deviceAccount,
    this.shippedLocales = const ['en'],
    this.appLock,
    this.currency = 'THB',
    this.onboarded = true,
    this.config = const AppConfig(flavor: Flavor.staging),
    this.plus,
    this.pigTips,
    this.photos,
    this.receiptPicker,
    this.drafts,
    this.appIcons,
    this.letters = false,
    this.realLaunchActions,
    Clock? clock,
  }) : clock = clock ?? testClock,
       prefs = MemoryLocalPrefs(
         language: chosenLocale,
         deviceAccount: deviceAccount,
       ),
       device = FakeDevice(
         languageCode: deviceLanguage,
         countryCode: deviceCountry,
         localeName: deviceLocaleName,
       );

  /// The app's clock (the session and services); [MovableClock] to move it.
  final Clock clock;
  final MemoryLocalPrefs prefs;
  final FakeDevice device;
  final reminders = FakeReminderScheduler();
  final notifications = FakeNotifications();
  final launchActions = FakeLaunchActions();

  /// The real launch actions in place of [launchActions], for a test of
  /// what the shell does with an Add they turn down; null: the fake.
  final LaunchActions? realLaunchActions;
  int stagingErrors = 0;
  final List<String> shippedLocales;

  /// App lock; null = the feature off.
  final AppLock? appLock;

  /// The journal's currency.
  final String currency;

  /// Whether onboarding is done: tests start on Home unless they say not.
  final bool onboarded;

  /// Whether Home may show the pig's monthly letter. Only the letter's own
  /// tests ask for it: for the rest, [pump] puts the letter of the month
  /// before today away (as "Thanks!" does), so their screens stay as made.
  final bool letters;

  /// The build's configuration (a Sentry DSN, the policy and help links).
  final AppConfig config;

  /// Piggybow Plus; null = a build without it (PLUS_ENABLED off). [pump]
  /// starts it, as main does.
  final PlusEntitlement? plus;

  /// Pig tips; null = a build without them.
  final PigTips? pigTips;

  /// Receipt photos' folder (an in-memory one in widget tests); null = none.
  final ReceiptPhotos? photos;

  /// The photo picker; null = the sheet offers no photo.
  final ReceiptPicker? receiptPicker;

  /// The entry sheet's draft file (an in-memory one); null = none kept.
  final DraftFile? drafts;

  /// The app icon's switch (feature 44); null: none, as most tests.
  final AppIconPlatform? appIcons;

  late final DeviceBackend backend;
  late final AppSession session;

  /// The journal, in memory; entry ids are entry-1, entry-2…
  late final JournalStore journal;
  late final LocalDay localDay;
  int _ids = 0;

  /// The home-screen widget's store, recorded (never the real channel).
  final widgetBridge = FakeWidgetBridge();

  /// Device account ids: device-1, then device-2 after Delete everything…
  int _deviceIds = 0;

  late final services = AppServices(
    clock: clock,
    localDay: localDay,
    journal: journal,
    reminders: reminders,
    notifications: notifications,
    launchActions: realLaunchActions ?? launchActions,
    // On the real channel: a test that wants its calls mocks it.
    rating: RatingPrompt(
      prefs: prefs,
      clock: clock,
      localDay: localDay,
      lock: appLock,
    ),
    appLock: appLock,
    plus: plus,
    pigTips: pigTips,
    receiptPicker: receiptPicker,
    widget: widgetBridge,
    appIcons: appIcons,
    stagingTestError: () => stagingErrors++,
    onboarded: onboarded,
  );

  /// Opens the journal and today (call before adding test data; [pump]
  /// calls it when a test didn't).
  Future<void> openJournal() async {
    if (_journalOpen) return;
    _journalOpen = true;
    // sembast pauses a long read for 100 µs every 4 ms of real time, on a
    // timer: in a widget test that timer only fires when a pump moves the
    // fake clock, so a read the app starts by itself (the repeats' catch-up
    // at start) could stall between frames and finish after the test is
    // done with the journal. In memory, nothing needs the pause.
    disableSembastCooperator();
    journal = await JournalStore.inMemory(
      clock: clock,
      newId: () => 'entry-${++_ids}',
      photos: photos,
      drafts: drafts,
    );
    await journal.setCurrency(currency);
    if (onboarded) await journal.setOnboarded();
    localDay = LocalDay(clock: clock, device: device);
    await localDay.refresh();
  }

  bool _journalOpen = false;

  Future<void> pump(WidgetTester tester, {String? location}) async {
    await initializeDateFormatting();
    // The store works on real time (not the test's fake one).
    await tester.runAsync(openJournal);
    if (!letters) {
      final today = localDay.today;
      final month = wireDate(DateTime(today.year, today.month - 1)).substring(0, 7);
      await tester.runAsync(() => journal.dismissLetter(month));
    }
    backend = await DeviceBackend.open(
      prefs: prefs,
      timeZone: await device.timeZone(),
      country: device.countryCode,
      newId: () => 'device-${++_deviceIds}',
      now: clock.nowUtc,
    );
    session = AppSession(
      auth: backend,
      account: backend,
      prefs: prefs,
      device: device,
      anonStart: true,
      // No periodic retry timer in tests (none may be left pending).
      reconnectEvery: null,
      shippedLocales: shippedLocales,
      clock: clock,
    );
    await session.restore();
    await plus?.start();
    await tester.pumpWidget(
      PiggybowApp(
        config: config,
        session: session,
        services: services,
        router: buildRouter(
          session: session,
          initialLocation: location ?? Routes.home,
          onboarded: services.onboarded,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Finder byId(String id) => find.bySemanticsIdentifier(id);

extension Driver on WidgetTester {
  /// Scrolls a lazily built list until [id] exists.
  ///
  /// In the list that holds it (F-FLAKE-1, decision 144): once it's built,
  /// its own Scrollable brings it into view; before that, [scrollable], or
  /// the list on top (hit at its centre, so never one under a sheet) is
  /// scrolled until it's built. Then a frame, so the next look sees the
  /// screen as it now is.
  Future<void> revealId(String id, {Finder? scrollable}) async {
    final built = find.bySemanticsIdentifier(id, skipOffstage: false);
    if (byId(id).evaluate().isEmpty && built.evaluate().isEmpty) {
      await scrollUntilVisible(
        byId(id),
        200,
        scrollable: scrollable ?? find.byType(Scrollable).hitTestable().first,
      );
    }
    // The one on screen when there is one: a route below can hold a widget
    // with the same id, and it comes first in tree order.
    await ensureVisible(
      byId(id).evaluate().isNotEmpty ? byId(id) : built.first,
    );
    // A frame after the jump: byId reads the last frame's semantics, so the
    // next revealId would check a stale screen and drag past its row
    // (F-FLAKE-1).
    await pump();
  }

  /// OK after a PIN's [typed] digits, only while the pad still holds them:
  /// a pad that knows the PIN's length has already checked it at its last
  /// digit (F-PIN-AUTOSUBMIT). The device flows' pin.yaml does the same.
  Future<void> pinOk(int typed) async {
    final dots = byId('pin-dots');
    if (dots.evaluate().isEmpty) return;
    if (pinDotsHeld(this) != '$typed') return;
    await tap(byId('pin-key-ok'));
  }

  /// Enter after a PIN's [typed] digits, only while the pad still holds
  /// them (as [pinOk], for a PIN typed on a keyboard).
  Future<void> pinEnter(int typed) async {
    final dots = byId('pin-dots');
    if (dots.evaluate().isEmpty) return;
    if (pinDotsHeld(this) != '$typed') return;
    await sendKeyEvent(LogicalKeyboardKey.enter);
  }

  Future<void> tapId(String id) async {
    await revealId(id);
    await pumpAndSettle();
    await tap(byId(id));
    await pumpAndSettle();
  }

  Future<void> enterId(String id, String text) async {
    await enterText(
      find.descendant(of: byId(id), matching: find.byType(TextField)),
      text,
    );
    await pumpAndSettle();
  }

  /// [id] is on screen for the person using it: built, and in the live
  /// semantics tree a screen reader reads (F-EXPECT-REACHABLE). byId alone
  /// matches a built widget, so a screen under the lock (ExcludeSemantics) or
  /// behind a sheet (BlockSemantics) would pass; this doesn't.
  void expectScreen(String id) {
    expect(byId(id), findsOneWidget, reason: 'expected $id');
    // Never a pass on an empty tree: with semantics off, nothing is reachable
    // and nothing could be checked.
    expect(binding.semanticsEnabled, isTrue, reason: 'semantics off: $id');
    expect(
      find.semantics.byPredicate((n) => n.identifier == id),
      findsOne,
      reason: '$id is built but not reachable (under the lock or a sheet)',
    );
  }

  /// [id] is built, whether or not it can be reached: a screen meant to be
  /// behind something (a sheet, the lock). Say which in the call's reason.
  void expectBuilt(String id, {required String behind}) =>
      expect(byId(id), findsOneWidget, reason: '$id, built behind $behind');

  /// The focus of [id]'s control: the first [Focus] under it (its InkWell's,
  /// its button's).
  FocusNode focusOfId(String id) {
    final focus = find
        .descendant(of: byId(id), matching: find.byType(Focus))
        .first;
    return Focus.of(
      element(
        find
            .descendant(of: focus, matching: find.byWidgetPredicate((_) => true))
            .first,
      ),
      // Only read: its first descendant is the Focus's own scope, which
      // can't depend on itself.
      createDependency: false,
    );
  }

  /// [id]'s control used with the keyboard: a key first (the phone is then
  /// used by keys, as after Tab), the control focused, then Enter.
  Future<void> pressId(String id) async {
    await revealId(id);
    await pumpAndSettle();
    await sendKeyEvent(LogicalKeyboardKey.tab);
    await pump();
    focusOfId(id).requestFocus();
    await pump();
    await sendKeyEvent(LogicalKeyboardKey.enter);
    await pumpAndSettle();
  }

  /// Whether the keyboard focus is on [f] or inside it.
  bool focusIn(Finder f) {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at == null) return false;
    final targets = f.evaluate().toSet();
    if (targets.contains(at)) return true;
    var inside = false;
    at.visitAncestorElements((e) {
      inside = targets.contains(e);
      return !inside;
    });
    return inside;
  }
}

/// A clock a test moves by hand.
class MovableClock extends Clock {
  MovableClock(this.now);

  DateTime now;

  @override
  DateTime nowUtc() => now;
}

/// Tests run at Friday 2 October 2026, 08:30 in Bangkok (01:30 UTC).
final testClock = Clock(fixed: DateTime.parse('2026-10-02T08:30:00+07:00'));

/// The home-screen widget's store, recorded: each snapshot, and each clear.
class FakeWidgetBridge implements WidgetBridge {
  final updates = <String>[];
  int clears = 0;

  @override
  Future<void> update(String snapshotJson) async => updates.add(snapshotJson);

  @override
  Future<void> clear() async => clears++;
}

/// [pin] stored the way it was before F-PIN-AUTOSUBMIT: `v2:<salt>:<hash>`,
/// with no length, so the pad shows 6 dots and checks it on OK only.
String v2PinValue(String pin, {int iterations = 50}) {
  final salt = List<int>.generate(16, (i) => i + 1);
  final hash = pbkdf2(utf8.encode(pin), salt, iterations);
  return 'v2:${base64Encode(salt)}:${base64Encode(hash)}';
}

/// [lock]'s PIN made a v2 one ([v2PinValue]) and read again: for tests
/// whose subject is OK itself. Locked afterwards.
Future<void> useV2Pin(AppLock lock, String pin) async {
  await lock.store.write(
    'app_lock.pin_hash',
    v2PinValue(pin, iterations: lock.iterations),
  );
  await lock.load();
}

/// How many digits the PIN pad's dots hold: the count their label starts
/// with ("2 of 4 digits", "2 chiffres sur 4": never the digits). Read from
/// the widget, so it works with semantics off too; the pad on top when two
/// are up (a step switching, a route below). The device flows' pin.yaml
/// reads the same leading count.
String pinDotsHeld(WidgetTester tester) => RegExp(r'^\d+')
    .firstMatch(
      tester
          .widget<Semantics>(
            find.descendant(
              of: byId('pin-dots').last,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.label != null,
              ),
            ),
          )
          .properties
          .label!,
    )!
    .group(0)!;
