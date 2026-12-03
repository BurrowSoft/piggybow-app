import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:piggybow/core/device.dart';
import 'package:piggybow/core/local_prefs.dart';
import 'package:piggybow/data/fake_backend.dart';
import 'package:piggybow/money/money.dart';
import 'package:piggybow/session/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A phone whose language can change while the app runs (Android's per-app
/// language setting).
class _Phone implements DeviceContext {
  _Phone(this.languageCode, {this.countryCode, this.localeName = 'en_US'});

  @override
  String languageCode;

  @override
  final String? countryCode;

  @override
  final String localeName;

  @override
  Future<String> timeZone() async => 'Asia/Bangkok';
}

/// The app's language: the one chosen in Me → Language (feature 33), else
/// the phone's, Android's per-app setting included, when it ships (decision
/// 97), else English. Stored only when chosen; what older builds stored with
/// no choice made keeps no one in English. Only the words and dates follow
/// it: money and numbers keep the phone's format.
void main() {
  const five = ['en', 'de', 'pt', 'es', 'fr'];

  AppSession on(_Phone phone, {LocalPrefs? prefs}) {
    final backend = FakeBackend();
    return AppSession(
      auth: backend,
      account: backend,
      prefs: prefs ?? MemoryLocalPrefs(),
      device: phone,
      anonStart: true,
      shippedLocales: five,
    );
  }

  test("nothing chosen: the phone's language when it ships, else English", () {
    for (final (phone, shown) in [
      ('en', 'en'),
      ('de', 'de'),
      ('pt', 'pt'),
      ('es', 'es'),
      ('fr', 'fr'),
      ('it', 'en'),
      ('th', 'en'),
      ('ja', 'en'),
    ]) {
      expect(on(_Phone(phone)).locale, Locale(shown), reason: phone);
    }
  });

  test("an older build's stored language changes nothing, and nothing is "
      'stored without a choice', () async {
    // Builds before 29 Nov stored the first start's language here, with no
    // choice made.
    SharedPreferences.setMockInitialValues({
      'device.locale': 'en',
      'device.welcome_seen': true,
    });
    final before = await SharedLocalPrefs.load();
    final session = on(_Phone('de'), prefs: before);
    expect(session.locale, const Locale('de'));
    expect(session.chosenLanguage, isNull);
    expect(session.languageChosen, isTrue, reason: 'no Language step');
    await pumpEventQueue();
    expect(before.language, isNull);

    final fresh = MemoryLocalPrefs();
    expect(on(_Phone('fr'), prefs: fresh).locale, const Locale('fr'));
    await pumpEventQueue();
    expect(fresh.language, isNull);
  });

  test("a choice wins over the phone, at once; the phone's language removes "
      'it', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedLocalPrefs.load();
    final phone = _Phone('en');
    final session = on(phone, prefs: prefs);
    var heard = 0;
    session.addListener(() => heard++);

    await session.chooseLanguage('de');
    expect(
      (session.locale, session.chosenLanguage, prefs.language, heard),
      (const Locale('de'), 'de', 'de', 1),
    );
    // Kept on this phone, under its own key.
    expect((await SharedPreferences.getInstance()).getString('device.language'), 'de');

    // The phone's language changing doesn't move a choice.
    phone.languageCode = 'fr';
    session.deviceLocaleChanged();
    expect((session.locale, heard), (const Locale('de'), 1));

    await session.chooseLanguage(null);
    expect(
      (session.locale, session.chosenLanguage, prefs.language, heard),
      (const Locale('fr'), null, null, 2),
    );
    expect(
      (await SharedPreferences.getInstance()).containsKey('device.language'),
      isFalse,
      reason: 'removed, not stored as the phone\'s',
    );
  });

  test('choosing the language already shown: stored and heard (Me names '
      'it)', () async {
    final prefs = MemoryLocalPrefs();
    final session = on(_Phone('de'), prefs: prefs);
    var heard = 0;
    session.addListener(() => heard++);
    await session.chooseLanguage('de');
    expect(
      (session.locale, session.chosenLanguage, prefs.language, heard),
      (const Locale('de'), 'de', 'de', 1),
    );
  });

  test("a stored language this build doesn't ship: the phone's", () {
    final session = on(_Phone('es'), prefs: MemoryLocalPrefs(language: 'it'));
    expect(session.locale, const Locale('es'));
    expect(session.chosenLanguage, isNull);
  });

  test('a change on the phone while the app runs: listeners hear it once, '
      'and only when the language shown changes', () {
    final phone = _Phone('en');
    final session = on(phone);
    var heard = 0;
    session.addListener(() => heard++);

    session.deviceLocaleChanged();
    expect(heard, 0, reason: 'nothing changed');

    phone.languageCode = 'de';
    session.deviceLocaleChanged();
    expect((session.locale, heard), (const Locale('de'), 1));

    // Not shipped: English.
    phone.languageCode = 'it';
    session.deviceLocaleChanged();
    expect((session.locale, heard), (const Locale('en'), 2));

    // Still English: nothing to hear.
    phone.languageCode = 'ja';
    session.deviceLocaleChanged();
    expect(heard, 2);
  });

  test('English chosen on a German phone: month names in English, money '
      'as the phone writes it', () async {
    await initializeDateFormatting();
    final session = on(
      _Phone('de', countryCode: 'DE', localeName: 'de_DE'),
      prefs: MemoryLocalPrefs(),
    );
    final october = DateTime(2026, 10, 2);
    // The control: nothing chosen, German.
    expect(DateFormat.MMMM(session.dateLocale).format(october), 'Oktober');

    await session.chooseLanguage('en');
    expect(session.locale, const Locale('en'));
    expect(DateFormat.MMMM(session.dateLocale).format(october), 'October');
    // The phone's format: "1.234,56 €", whatever the language.
    final money = formatMoney(123456, 'EUR', session.device.localeName);
    expect(money, startsWith('1.234,56'));
    expect(money, contains('€'));
  });
}
