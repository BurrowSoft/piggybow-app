import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/core/app_lock.dart';
import 'package:piggybow/features/add/entry_sheet.dart';
import 'package:piggybow/features/plus/fake_plus_store.dart';
import 'package:piggybow/features/plus/plus_entitlement.dart';
import 'package:piggybow/features/plus/plus_store.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/journal/goal.dart';
import 'package:piggybow/pig/pig_mood.dart' show HappyPick;
import 'package:piggybow/repeat/repeat.dart';
import 'package:piggybow/router.dart';

import '../app_lock_test.dart' show FakeBiometrics;
import '../helpers.dart';
import '../helpers/fake_backup.dart';
import '../helpers/fonts.dart';
import 'layout_matrix.dart';
import 'stress.dart';

/// A phone set to each language added beside English: its language, its
/// region (dates and amounts are written its way), and the currency most
/// people there keep.
const _phones = [
  (code: 'de', localeName: 'de_DE', country: 'DE', currency: 'EUR'),
  (code: 'pt', localeName: 'pt_BR', country: 'BR', currency: 'BRL'),
  (code: 'es', localeName: 'es_ES', country: 'ES', currency: 'EUR'),
  (code: 'fr', localeName: 'fr_FR', country: 'FR', currency: 'EUR'),
];

/// The build every screen here runs in: Plus built in but not bought, so
/// Home's New goal, the grid's Add category, Me's Plus rows and Summary's
/// Patterns teaser all show; and the help, terms and privacy links. A build
/// without Plus shows the same screens with those left out.
const _plusBuild = AppConfig(
  flavor: Flavor.staging,
  plusEnabled: true,
  supportUrl: 'https://example.invalid/support',
  termsUrl: 'https://example.invalid/terms',
  privacyUrl: 'https://example.invalid/privacy',
);

/// The main screens in each language added beside English, on a phone set
/// to it (the app follows the phone's language): at 320 and 360 dp, text ×1
/// and ×2, each long screen checked from its top to its end. German's long
/// words at text ×2 are the hardest fit. The English layout tests check each
/// screen's many states; these check one full state of each screen in each
/// language.
void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    // Me ends with the app's version.
    PackageInfo.setMockInitialValues(
      appName: 'Piggybow',
      packageName: 'com.burrowsoft.piggybow',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  const owned = PlusProof(token: 't1', productId: plusPlayProductId);

  // Light only: the theme changes colours, never sizes, so the dark cases
  // would add time and check nothing new.
  final lightCases = layoutCases.where((c) => c.brightness == Brightness.light);

  // A language added to the app must be added here too, or this fails.
  test('every shipped language besides English is checked here', () {
    expect(
      [for (final phone in _phones) phone.code],
      AppConfig.shippedLanguages.where((code) => code != 'en').toList(),
    );
  });

  /// Pumps frames until [f] shows, then lets the rest settle.
  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  /// Pumps frames, with real time between them, until [f] shows.
  Future<void> waitFor(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 60 && f.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Finder listOf(String screenId) => find
      .descendant(of: byId(screenId), matching: find.byType(Scrollable))
      .first;

  Finder sheetList() => find
      .descendant(of: find.byType(EntrySheet), matching: find.byType(Scrollable))
      .first;

  /// Scrolls [list] until [id] is on screen, then lets the frame settle: a
  /// tap right after a scroll would use the old layout.
  Future<void> reveal(WidgetTester tester, Finder list, String id) async {
    await tester.scrollUntilVisible(byId(id), 120, scrollable: list);
    await tester.pumpAndSettle();
  }

  /// Checks every part of [list], scrolled from its top to its end, then
  /// goes back to its top. The end must be reached: a long list checked only
  /// in part would pass while its last screens went unseen.
  Future<void> checkScrolled(
    WidgetTester tester,
    Finder list,
    String state,
  ) async {
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(0);
    await tester.pump();
    for (var i = 0; i < 30; i++) {
      await expectSoundLayout(
        tester,
        reason: '$state at ${position.pixels.round()}',
      );
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.7).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
    }
    expect(
      position.pixels,
      greaterThanOrEqualTo(position.maxScrollExtent),
      reason: '$state: checked to its end',
    );
    position.jumpTo(0);
    await tester.pumpAndSettle();
  }

  /// Home's week: a goal with a save toward it today, a plan, a spend this
  /// week that felt worth it, and yesterday's spend with no feeling yet,
  /// which Home asks about. Timeline and the sheets use it too: entry-1 is
  /// the spend on an older day.
  Future<void> week(TestApp app) async {
    final t = DateTime.utc(2026, 9, 20);
    await app.journal.putGoal(
      Goal(
        id: 'g1',
        name: goal40,
        targetMinor: 100000,
        createdAt: t,
        updatedAt: t,
      ),
    );
    await app.journal.setPlanMinor(20000);
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 4550,
      currency: app.currency,
      localDate: '2026-09-29',
      category: SpendCategory.groceries,
      feeling: Feeling.worthIt,
    );
    await app.journal.addEntry(
      type: EntryType.saved,
      amountMinor: 32000,
      currency: app.currency,
      localDate: '2026-10-02',
    );
    await app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 1250,
      currency: app.currency,
      localDate: '2026-10-01',
      category: SpendCategory.transport,
    );
  }

  /// Spends with feelings over the last weeks, as Patterns' own golden test
  /// has them (Food, Saturdays and Fun stand out), with a plan and a save
  /// this week: every card of Summary's week, and enough for Patterns and
  /// its teaser.
  Future<void> feltWeeks(TestApp app) async {
    Future<void> spend(
      Feeling feeling, {
      SpendCategory category = SpendCategory.food,
      String day = '2026-10-01',
    }) => app.journal.addEntry(
      type: EntryType.spent,
      amountMinor: 500,
      currency: app.currency,
      localDate: day,
      category: category,
      feeling: feeling,
    );

    for (var i = 0; i < 10; i++) {
      await spend(
        Feeling.notSure,
        category: SpendCategory.other,
        day: '2026-09-30',
      );
    }
    for (var i = 0; i < 5; i++) {
      await spend(Feeling.worthIt);
    }
    for (var i = 0; i < 4; i++) {
      await spend(Feeling.worthIt, category: SpendCategory.fun);
    }
    await spend(Feeling.notSure, category: SpendCategory.fun);
    for (final day in [
      '2026-09-26',
      '2026-09-19',
      '2026-09-12',
      '2026-09-05',
      '2026-08-29',
    ]) {
      await spend(Feeling.worthIt, category: SpendCategory.other, day: day);
    }
    await app.journal.setPlanMinor(15000);
    await app.journal.addEntry(
      type: EntryType.saved,
      amountMinor: 5000,
      currency: app.currency,
      localDate: '2026-10-02',
    );
  }

  for (final phone in _phones) {
    group(phone.code, () {
      /// The app on a phone set to this language, in [_plusBuild]: Plus not
      /// bought unless [store] owns it.
      TestApp phoneApp(
        LayoutCase c, {
        FakePlusStore? store,
        AppLock? lock,
        bool onboarded = true,
        String? currency,
      }) => TestApp(
        shippedLocales: AppConfig.shippedLanguages,
        deviceLanguage: phone.code,
        deviceCountry: phone.country,
        deviceLocaleName: phone.localeName,
        currency: currency ?? phone.currency,
        onboarded: onboarded,
        appLock: lock,
        config: _plusBuild,
        plus: PlusEntitlement(
          store: store ?? FakePlusStore(),
          hint: MemoryPlusHint(),
          clock: testClock,
        ),
      )..prefs.appearance = c.appearance;

      /// The screen is in this language: had the app not followed the
      /// phone, every check would pass in English.
      void expectLanguage(WidgetTester tester, Finder screen) => expect(
        Localizations.localeOf(tester.element(screen)).languageCode,
        phone.code,
        reason: 'shown in ${phone.code}',
      );

      Future<void> openHome(WidgetTester tester, LayoutCase c) async {
        setLayout(tester, c);
        final app = phoneApp(c);
        await tester.runAsync(app.openJournal);
        await tester.runAsync(() => week(app));
        await app.pump(tester);
        await settle(tester, byId('home-pig-line'));
        expectLanguage(tester, byId('home-screen'));
      }

      /// Opens a Timeline row with a tap near its top: a tall row's middle
      /// can sit under the tab bar.
      Future<void> openRow(WidgetTester tester, String id) async {
        await reveal(tester, listOf('timeline-screen'), id);
        await tester.tapAt(
          tester.getRect(byId(id)).topLeft + const Offset(24, 16),
        );
        await tester.pumpAndSettle();
      }

      // No pig tips here: they're offered only while the app is in English
      // (PigTips.offered), so their consent sheet never shows in these
      // languages.
      for (final c in lightCases) {
        testWidgets(
          'Home: a goal and a save, the plan, this week, yesterday ($c)',
          (tester) async {
            await openHome(tester, c);
            await checkScrolled(
              tester,
              listOf('home-screen'),
              '${phone.code} Home',
            );
          },
        );

        testWidgets(
          'the Add sheet: a spend, its category and feeling picked ($c)',
          (tester) async {
            await openHome(tester, c);
            await tester.tapId('home-add');
            expectLanguage(tester, find.byType(EntrySheet));
            // The amount as read shows under the field; the category brings
            // its last amounts.
            await tester.enterId('add-amount', '1250');
            await reveal(tester, sheetList(), 'add-cat-groceries');
            await tester.tap(byId('add-cat-groceries'));
            await tester.pumpAndSettle();
            await reveal(tester, sheetList(), 'add-feel-not-sure');
            await tester.tap(byId('add-feel-not-sure'));
            FocusManager.instance.primaryFocus?.unfocus();
            await tester.pumpAndSettle();
            await checkScrolled(tester, sheetList(), '${phone.code} Add');
          },
        );

        testWidgets('the Edit sheet: a spend on an older day ($c)', (
          tester,
        ) async {
          await openHome(tester, c);
          await tester.tapId('tab-timeline');
          await settle(tester, byId('tl-add'));
          await openRow(tester, 'tl-row-entry-1');
          expectLanguage(tester, find.byType(EntrySheet));
          await checkScrolled(tester, sheetList(), '${phone.code} Edit');
        });

        testWidgets(
          'Me: every section, the reminder on with notifications off ($c)',
          (tester) async {
            setLayout(tester, c);
            // The lock is off: its row shows, and nothing locks.
            final app = phoneApp(
              c,
              lock: AppLock(
                store: MemorySecretStore(),
                biometrics: FakeBiometrics(),
                iterations: 50,
              ),
            )..notifications.grant = false;
            await tester.runAsync(app.openJournal);
            await tester.runAsync(() async {
              await app.journal.setPicks(HappyPick.values.toSet());
              await app.journal.setPlanMinor(999999999999);
            });
            await app.pump(tester, location: '/me');
            await settle(tester, byId('me-happy'));
            expectLanguage(tester, byId('me-screen'));
            await tester.tapId('me-reminder');
            await settle(tester, byId('me-open-settings'));
            await checkScrolled(tester, listOf('me-screen'), '${phone.code} Me');
          },
        );

        testWidgets('Timeline: three days ($c)', (tester) async {
          await openHome(tester, c);
          await tester.tapId('tab-timeline');
          await settle(tester, byId('tl-add'));
          expectLanguage(tester, byId('timeline-screen'));
          await checkScrolled(
            tester,
            listOf('timeline-screen'),
            '${phone.code} Timeline',
          );
        });

        testWidgets(
          'Summary: this week, every card, then the Patterns teaser ($c)',
          (tester) async {
            setLayout(tester, c);
            final app = phoneApp(c);
            await tester.runAsync(app.openJournal);
            await tester.runAsync(() => feltWeeks(app));
            await tester.runAsync(app.plus!.refresh);
            await app.pump(tester);
            await tester.tapId('tab-summary');
            await settle(tester, byId('sum-period-label'));
            expectLanguage(tester, byId('summary-screen'));
            await checkScrolled(
              tester,
              listOf('summary-screen'),
              '${phone.code} Summary',
            );
            // Plus not bought: the teaser ends the list just checked.
            await tester.scrollUntilVisible(
              byId('sum-patterns-teaser'),
              200,
              scrollable: listOf('summary-screen'),
            );
            expect(byId('sum-patterns-teaser'), findsOneWidget);
          },
        );

        testWidgets('Patterns, with Plus: three patterns ($c)', (
          tester,
        ) async {
          setLayout(tester, c);
          final app = phoneApp(c, store: FakePlusStore()..owns = const [owned]);
          await tester.runAsync(app.openJournal);
          await tester.runAsync(() => feltWeeks(app));
          await tester.runAsync(app.plus!.refresh);
          await app.pump(tester, location: SummaryRoutes.patterns);
          await settle(tester, byId('patterns-line-0'));
          expectLanguage(tester, byId('patterns-screen'));
          await checkScrolled(
            tester,
            listOf('patterns-screen'),
            '${phone.code} Patterns',
          );
        });

        testWidgets(
          'the Plus paywall: a long store price, a payment waiting ($c)',
          (tester) async {
            setLayout(tester, c);
            // A long price, with the spaces some stores put in it.
            final app = phoneApp(
              c,
              store: FakePlusStore(yearly: 'IDR 899.000,00')
                ..nextOutcome = const PlusPending(),
            );
            await tester.runAsync(app.openJournal);
            await app.pump(tester, location: PlusRoutes.paywall);
            await settle(tester, byId('plus-restore'));
            expectLanguage(tester, byId('plus-screen'));
            // A payment waiting for the store: its note under the plan.
            await tester.tapId('plus-plan-yearly-start');
            await settle(tester, byId('plus-note'));
            await checkScrolled(
              tester,
              listOf('plus-screen'),
              '${phone.code} Plus',
            );
          },
        );

        testWidgets(
          'onboarding: Welcome, the picks with the plan field, the first goal ($c)',
          (tester) async {
            setLayout(tester, c);
            // One of the longest currency lines, as in onboarding's own
            // layout test.
            final app = phoneApp(c, onboarded: false, currency: 'ILS');
            await tester.runAsync(app.openJournal);
            await app.pump(tester);
            tester.expectScreen('onb-welcome');
            expectLanguage(tester, byId('onb-welcome'));
            await checkScrolled(
              tester,
              listOf('onb-welcome'),
              '${phone.code} O1',
            );
            await tester.tapId('onb-start');
            tester.expectScreen('onb-happy');
            // The plan picked: its amount field shows under its card.
            await tester.tapId('onb-pick-plan');
            await checkScrolled(
              tester,
              listOf('onb-happy'),
              '${phone.code} O2',
            );
            // Longer words push the field down: at text ×2 it can be past
            // the part of the list that's built.
            await reveal(tester, listOf('onb-happy'), 'onb-plan');
            await tester.enterId('onb-plan', '100');
            await tester.tapId('onb-continue');
            tester.expectScreen('onb-goal');
            await checkScrolled(
              tester,
              listOf('onb-goal'),
              '${phone.code} O3',
            );
          },
        );

        testWidgets('Me → Back up to a file, with its too-short line ($c)', (
          tester,
        ) async {
          FakeBackup().install();
          setLayout(tester, c);
          final app = phoneApp(c);
          await tester.runAsync(app.openJournal);
          await app.pump(tester, location: MeRoutes.backup);
          tester.expectScreen('backup-screen');
          expectLanguage(tester, byId('backup-screen'));
          // Each field brought into view first: longer words push them down.
          await reveal(tester, listOf('backup-screen'), 'backup-password');
          await tester.enterId('backup-password', 'short');
          await reveal(tester, listOf('backup-screen'), 'backup-again');
          await tester.enterId('backup-again', 'short');
          await tester.tapId('backup-go');
          expect(byId('backup-error'), findsOneWidget);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await checkScrolled(
            tester,
            listOf('backup-screen'),
            '${phone.code} Backup',
          );
        });

        testWidgets(
          "a repeat's page: Me → Repeating entries → a monthly spend ($c)",
          (tester) async {
            setLayout(tester, c);
            final app = phoneApp(c);
            await tester.runAsync(app.openJournal);
            // Every month on the 1st from 1 October, with no note, so the
            // page is named by its category. The repeat is entry-1.
            await tester.runAsync(
              () => app.journal.addEntry(
                type: EntryType.spent,
                amountMinor: 120000,
                currency: app.currency,
                localDate: '2026-10-01',
                category: SpendCategory.home,
                repeat: const RepeatSchedule.monthly(1),
                today: '2026-10-01',
              ),
            );
            await app.pump(tester);
            await waitFor(tester, byId('home-screen'));
            await tester.tapId('tab-me');
            await tester.tapId('me-repeats');
            await waitFor(tester, byId('repeat-row-entry-1'));
            await tester.tapId('repeat-row-entry-1');
            await waitFor(tester, byId('repeat-amount'));
            expectLanguage(tester, byId('repeat-screen'));
            await checkScrolled(
              tester,
              listOf('repeat-screen'),
              '${phone.code} Repeat',
            );
          },
        );
      }
    });
  }
}
