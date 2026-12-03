import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/backup/backup_snapshot.dart';
import 'package:piggybow/core/app_config.dart';
import 'package:piggybow/data/models.dart' show ReminderTime;
import 'package:piggybow/features/me/language_picker.dart';
import 'package:piggybow/features/me/me_actions.dart';
import 'package:piggybow/journal/category.dart';
import 'package:piggybow/journal/entry.dart';
import 'package:piggybow/l10n/gen/app_localizations.dart';

import 'helpers.dart';

/// Me → Language (feature 33): the row; the picker, a radio group with each
/// language in its own name; the app in the chosen language at once, the
/// reminder's text too; "Phone's language" removing the choice; Delete
/// everything resetting it; never in a backup file; and money still as the
/// phone writes it.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  Future<void> settle(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<TestApp> openMe(
    WidgetTester tester, {
    String deviceLanguage = 'en',
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    final app = TestApp(
      deviceLanguage: deviceLanguage,
      shippedLocales: AppConfig.shippedLanguages,
    );
    await app.pump(tester, location: '/me');
    await settle(tester, byId('me-happy'));
    return app;
  }

  /// Me → Language's row says [title] and [subtitle].
  void expectRow(WidgetTester tester, String title, String subtitle) {
    for (final text in [title, subtitle]) {
      expect(
        find.descendant(of: byId('me-language'), matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
  }

  Future<void> choose(WidgetTester tester, String? code) async {
    await tester.tapId('me-language');
    await tester.pumpAndSettle();
    await tester.tap(byId(languageRowId(code)));
    await tester.pumpAndSettle();
    await tester.revealId('me-language');
  }

  Finder tile(String? code) => find.descendant(
    of: byId(languageRowId(code)),
    matching: find.byType(RadioListTile<int>),
  );

  testWidgets("Me → Language: the phone's at first; the picker is a radio "
      'group, each language in its own name and spoken in it', (tester) async {
    final semantics = tester.ensureSemantics();
    await openMe(tester);
    await tester.revealId('me-language');
    expectRow(tester, en.meLanguage, en.meLanguagePhone);

    await tester.tapId('me-language');
    await tester.pumpAndSettle();
    expect(byId('language-sheet'), findsOneWidget);
    const order = [null, 'en', 'de', 'es', 'fr', 'pt'];
    final tops = [for (final code in order) tester.getTopLeft(tile(code)).dy];
    expect(tops, [...tops]..sort(), reason: 'in this order');

    expect(
      tester.getSemantics(tile(null)),
      isSemantics(
        label: en.meLanguagePhone,
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: true,
      ),
    );
    for (final (code, name) in const [
      ('en', 'English'),
      ('de', 'Deutsch'),
      ('es', 'Español'),
      ('fr', 'Français'),
      ('pt', 'Português (Brasil)'),
    ]) {
      expect(
        find.descendant(of: tile(code), matching: find.text(name)),
        findsOneWidget,
        reason: code,
      );
      final node = tester.getSemantics(tile(code));
      expect(
        node,
        isSemantics(
          isInMutuallyExclusiveGroup: true,
          hasCheckedState: true,
          isChecked: false,
        ),
        reason: code,
      );
      expect(node.getSemanticsData().label, contains(name));
      // Spoken in its own language: the span says which (TalkBack and
      // VoiceOver read the locale it carries).
      final text = tester.widget<Text>(
        find.descendant(of: tile(code), matching: find.text(name)),
      );
      expect((text.textSpan! as TextSpan).locale, Locale(code), reason: code);
    }
    semantics.dispose();
  });

  testWidgets('Deutsch: the app in German at once, stored; the row names it', (
    tester,
  ) async {
    final app = await openMe(tester);
    await choose(tester, 'de');
    tester.expectScreen('me-screen');
    expect(byId('language-sheet'), findsNothing);
    expect(app.prefs.language, 'de');
    expect(app.session.locale, const Locale('de'));
    expect(find.text(de.tabMe), findsWidgets);
    expect(find.text(en.tabMe), findsNothing);
    expectRow(tester, de.meLanguage, 'Deutsch');

    // Selected when the picker opens again.
    await tester.tapId('me-language');
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(tile('de')),
      isSemantics(isChecked: true),
    );
    expect(
      tester.getSemantics(tile(null)),
      isSemantics(isChecked: false),
    );
  });

  testWidgets("on a German phone: English chosen, then \"Phone's language\" "
      'removes the choice and the app is German again', (tester) async {
    final app = await openMe(tester, deviceLanguage: 'de');
    // The control: nothing chosen, the phone's German.
    await tester.revealId('me-language');
    expectRow(tester, de.meLanguage, de.meLanguagePhone);

    await choose(tester, 'en');
    expect(app.prefs.language, 'en');
    expectRow(tester, en.meLanguage, 'English');

    await choose(tester, null);
    expect(app.prefs.language, isNull, reason: 'removed, not stored');
    expect(app.session.locale, const Locale('de'));
    expectRow(tester, de.meLanguage, de.meLanguagePhone);
  });

  testWidgets("the reminder: planned again at once, in the chosen language's "
      'words', (tester) async {
    final app = await openMe(tester);
    await app.session.updateReminder(on: true, time: const ReminderTime(21, 0));
    await tester.pumpAndSettle();
    // The control: English first.
    expect(
      app.reminders.copy!.bodies,
      [en.notifBody1, en.notifBody2, en.notifBody3],
    );
    final before = app.reminders.replaces;

    await choose(tester, 'de');
    expect(app.reminders.replaces, greaterThan(before));
    final copy = app.reminders.copy!;
    expect(copy.bodies, [de.notifBody1, de.notifBody2, de.notifBody3]);
    expect(copy.channelName, de.reminderChannelName);
    expect(app.reminders.scheduled, isNotEmpty);
  });

  testWidgets("Delete everything: back to the phone's language", (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('pb_lang');
    addTearDown(() => temp.deleteSync(recursive: true));
    final app = await openMe(tester);
    await choose(tester, 'de');
    expect(app.session.locale, const Locale('de'));

    var heard = 0;
    app.session.addListener(() => heard++);
    final done = await tester.runAsync(
      () => deleteEverything(app.services, app.session, cache: () async => temp),
    );
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(app.prefs.language, isNull);
    expect(app.session.locale, const Locale('en'));
    expect(heard, greaterThan(0));
  });

  testWidgets("never in a backup file: it's this phone's setting", (
    tester,
  ) async {
    final app = await openMe(tester);
    await choose(tester, 'fr');
    expect(app.prefs.language, 'fr');
    final prefs = PrefsSnapshot.take(
      app.prefs,
      reminderOn: false,
      reminderTime: ReminderTime.defaultTime,
    );
    expect(prefs.localeCode, isNull);
  });

  // Timeline's day header: "Di., 10. März" in German, "Tue, Mar 10" in
  // English.
  for (final (chosen, month) in const [(null, 'März'), ('en', r'\bMar\b')]) {
    testWidgets('a German phone, ${chosen ?? 'nothing'} chosen: Timeline\'s '
        'month in ${chosen ?? 'de'}, the money as the phone writes it', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final app = TestApp(
        deviceLanguage: 'de',
        deviceCountry: 'DE',
        deviceLocaleName: 'de_DE',
        currency: 'EUR',
        shippedLocales: AppConfig.shippedLanguages,
        chosenLocale: chosen,
      );
      await tester.runAsync(app.openJournal);
      await tester.runAsync(
        () => app.journal.addEntry(
          type: EntryType.spent,
          amountMinor: 123456,
          currency: 'EUR',
          localDate: '2026-03-10',
          category: SpendCategory.food,
        ),
      );
      await app.pump(tester, location: '/timeline');
      await settle(tester, find.textContaining(RegExp(month)));
      tester.expectScreen('timeline-screen');
      expect(find.textContaining(RegExp(month)), findsWidgets);
      expect(find.textContaining('1.234,56'), findsWidgets);
    });
  }
}
