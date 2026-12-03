import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/backup/backup_snapshot.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/local_prefs.dart';
import 'package:piggybow/data/models.dart' show ReminderTime;
import 'package:piggybow/features/app_icon/app_icon.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';

import 'helpers.dart';

/// Feature 44: the app icon, one of four pigs. Happy is the default and free;
/// calm, delighted and sleepy are Plus. The phone shows the chosen icon only
/// while Plus is active; Android switches only as the app goes to the
/// background, iOS at once. The choice is this phone's: never in a backup.
void main() {
  group('the icon the phone shows', () {
    test('the chosen one while Plus is active; happy otherwise, and happy needs no Plus', () {
      expect(appliedIcon(AppIcon.calm, plusActive: true), AppIcon.calm);
      expect(appliedIcon(AppIcon.calm, plusActive: false), AppIcon.happy);
      expect(appliedIcon(null, plusActive: true), AppIcon.happy);
      expect(appliedIcon(AppIcon.happy, plusActive: false), AppIcon.happy);
      expect(appIconByName('sleepy'), AppIcon.sleepy);
      expect(appIconByName('dragon'), isNull, reason: 'a name an older build never wrote');
      expect(appIconByName(null), isNull);
    });
  });

  group('the keeper', () {
    AppIconKeeper keeper(FakeAppIcons icons, {AppIcon? chosen, bool plus = true}) =>
        AppIconKeeper(platform: icons, chosen: () => chosen, plusActive: () => plus);

    test('Android: nothing while the app is in front; the switch as it leaves, once', () async {
      final icons = FakeAppIcons(waitsForBackground: true);
      final k = keeper(icons, chosen: AppIcon.calm);
      await k.sync(leaving: false);
      expect(icons.sets, isEmpty);
      await k.sync(leaving: true);
      expect(icons.sets, [AppIcon.calm]);
      await k.sync(leaving: true);
      expect(icons.sets, [AppIcon.calm], reason: 'already on: nothing to do');
    });

    test('iOS: the switch at once', () async {
      final icons = FakeAppIcons(waitsForBackground: false);
      await keeper(icons, chosen: AppIcon.sleepy).sync(leaving: false);
      expect(icons.sets, [AppIcon.sleepy]);
    });

    test('Plus ended: happy comes back once; the choice stays for when Plus does', () async {
      final icons = FakeAppIcons(waitsForBackground: true, on: AppIcon.delighted);
      await keeper(icons, chosen: AppIcon.delighted, plus: false).sync(leaving: true);
      expect(icons.sets, [AppIcon.happy]);
    });

    test('nothing to read (no switch to ask): nothing switched', () async {
      final icons = FakeAppIcons(waitsForBackground: true, on: null);
      await keeper(icons, chosen: AppIcon.calm).sync(leaving: true);
      expect(icons.sets, isEmpty);
    });
  });

  group('this phone only', () {
    test("the choice isn't in a backup, and Delete everything clears it", () async {
      final prefs = MemoryLocalPrefs()..appIcon = 'calm';
      final json = BackupSnapshot(
        journal: const JournalSnapshot(entries: {}, goals: {}, settings: {}),
        prefs: PrefsSnapshot.take(prefs, reminderOn: false, reminderTime: ReminderTime.defaultTime),
      ).toJson();
      final carried = json['prefs']! as Map<String, Object?>;
      expect(carried.keys.toSet(), {'locale', 'appearance', 'palette', 'outfit', 'reminder_time', 'reminder_on', 'pig_name'});
      expect(carried.values, isNot(contains('calm')));
      await prefs.clear();
      expect(prefs.appIcon, isNull);
    });
  });

  group('Me → Your pig → App icon', () {
    const owned = PlusProof(token: 't1', productId: plusPlayProductId);

    setUp(() {
      PackageInfo.setMockInitialValues(
        appName: 'Piggybow',
        packageName: 'com.burrowsoft.piggybow',
        version: '0.1.0',
        buildNumber: '1',
        buildSignature: '',
      );
    });

    Future<void> settle(WidgetTester tester, Finder f) async {
      for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    Future<TestApp> open(
      WidgetTester tester, {
      bool plusBuild = true,
      bool plusOn = false,
      String? stored,
      FakeAppIcons? icons,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final store = FakePlusStore()..owns = plusOn ? const [owned] : const [];
      final plus = plusBuild ? PlusEntitlement(store: store, hint: MemoryPlusHint(), clock: testClock) : null;
      final app = TestApp(
        config: AppConfig(flavor: Flavor.staging, plusEnabled: plusBuild),
        plus: plus,
        appIcons: icons,
      )..prefs.appearance = 'light';
      if (stored != null) app.prefs.appIcon = stored;
      await tester.runAsync(app.openJournal);
      await app.pump(tester, location: '/me');
      await settle(tester, byId('me-screen'));
      return app;
    }

    Finder rowSays(String text) => find.descendant(of: byId('me-app-icon'), matching: find.text(text));

    /// The app going to the background, then back.
    void leave(WidgetTester tester) {
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    void comeBack(WidgetTester tester) {
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    testWidgets('a build without Plus: no App icon row', (tester) async {
      await open(tester, plusBuild: false);
      tester.expectScreen('me-screen');
      expect(byId('me-app-icon'), findsNothing);
    });

    testWidgets('Plus off: happy; a Plus icon opens the paywall, and closing it changes nothing', (tester) async {
      final icons = FakeAppIcons(waitsForBackground: true);
      final app = await open(tester, icons: icons);
      await tester.revealId('me-app-icon');
      expect(rowSays('Happy'), findsOneWidget);
      await tester.tapId('me-app-icon');
      tester.expectScreen('app-icon-sheet');
      expect(
        find.descendant(of: byId('app-icon-sheet'), matching: find.text('Plus')),
        findsNWidgets(3),
        reason: 'on each Plus icon, not on happy',
      );
      await tester.tapId('app-icon-calm');
      await settle(tester, byId('plus-restore'));
      tester.expectScreen('plus-screen');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(app.prefs.appIcon, isNull);
      leave(tester);
      await tester.pump();
      expect(icons.sets, isEmpty);
      comeBack(tester);
    });

    testWidgets(
      'Plus on, Android: the choice at once, the switch only as the app goes to the background, and the note says so',
      (tester) async {
        final icons = FakeAppIcons(waitsForBackground: true);
        final app = await open(tester, plusOn: true, icons: icons);
        await tester.revealId('me-app-icon');
        await tester.tapId('me-app-icon');
        tester.expectScreen('app-icon-sheet');
        expect(
          find.text(
            'Your new icon appears after you leave Piggybow. On some phones you may need to add it to your home screen again.',
          ),
          findsOneWidget,
        );
        await tester.tapId('app-icon-calm');
        await tester.pumpAndSettle();
        expect(byId('plus-screen'), findsNothing, reason: 'no paywall with Plus');
        expect(app.prefs.appIcon, 'calm');
        expect(rowSays('Calm'), findsOneWidget);
        expect(icons.sets, isEmpty, reason: 'nothing switches under the person');
        leave(tester);
        await tester.pump();
        expect(icons.sets, [AppIcon.calm]);
        comeBack(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'Plus on, iOS: the switch at once (the system says so itself), and no note',
      (tester) async {
        final icons = FakeAppIcons(waitsForBackground: false);
        final app = await open(tester, plusOn: true, icons: icons);
        await tester.revealId('me-app-icon');
        await tester.tapId('me-app-icon');
        tester.expectScreen('app-icon-sheet');
        expect(byId('app-icon-android-note'), findsNothing);
        await tester.tapId('app-icon-sleepy');
        await tester.pumpAndSettle();
        expect(app.prefs.appIcon, 'sleepy');
        expect(icons.sets, [AppIcon.sleepy]);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets('back to happy: the choice cleared, happy as the app leaves', (tester) async {
      final icons = FakeAppIcons(waitsForBackground: true, on: AppIcon.calm);
      final app = await open(tester, plusOn: true, stored: 'calm', icons: icons);
      await tester.revealId('me-app-icon');
      await tester.tapId('me-app-icon');
      await tester.tapId('app-icon-happy');
      await tester.pumpAndSettle();
      expect(app.prefs.appIcon, isNull);
      leave(tester);
      await tester.pump();
      expect(icons.sets, [AppIcon.happy]);
      comeBack(tester);
    });

    testWidgets('Plus ended: happy for now, the chosen icon named as coming back', (tester) async {
      final icons = FakeAppIcons(waitsForBackground: true, on: AppIcon.sleepy);
      final app = await open(tester, stored: 'sleepy', icons: icons);
      await tester.revealId('me-app-icon');
      expect(rowSays('Happy for now · Sleepy comes back with Plus'), findsOneWidget);
      leave(tester);
      await tester.pump();
      expect(icons.sets, [AppIcon.happy]);
      expect(app.prefs.appIcon, 'sleepy', reason: 'kept for when Plus comes back');
      comeBack(tester);
    });
  });
}

/// The platform's switch, recording each one.
class FakeAppIcons implements AppIconPlatform {
  FakeAppIcons({required this.waitsForBackground, this.on = AppIcon.happy});

  @override
  final bool waitsForBackground;
  AppIcon? on;
  final sets = <AppIcon>[];

  @override
  Future<AppIcon?> current() async => on;

  @override
  Future<void> set(AppIcon icon) async {
    sets.add(icon);
    on = icon;
  }
}
