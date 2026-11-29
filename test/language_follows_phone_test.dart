import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/device.dart';
import 'package:piggybow/core/local_prefs.dart';
import 'package:piggybow/data/fake_backend.dart';
import 'package:piggybow/session/app_session.dart';

/// A phone whose language can change while the app runs (Android's per-app
/// language setting).
class _Phone implements DeviceContext {
  _Phone(this.languageCode);

  @override
  String languageCode;

  @override
  String? get countryCode => null;

  @override
  String get localeName => 'en_US';

  @override
  Future<String> timeZone() async => 'Asia/Bangkok';
}

/// Decision 97: the app's language is the phone's, Android's per-app setting
/// included, when it ships, else English. Nothing is stored, there's no
/// picker, and someone who used the app before isn't kept in English.
void main() {
  const five = ['en', 'de', 'pt', 'es', 'fr'];

  AppSession on(_Phone phone, {MemoryLocalPrefs? prefs}) {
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

  test("the phone's language when it ships, else English", () {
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

  test('a stored choice or earlier use changes nothing, and nothing is '
      'stored', () async {
    final before = MemoryLocalPrefs(localeCode: 'en', welcomeSeen: true);
    final session = on(_Phone('de'), prefs: before);
    expect(session.locale, const Locale('de'));
    expect(session.languageChosen, isTrue, reason: 'nothing to choose');
    await pumpEventQueue();
    expect(before.localeCode, 'en', reason: 'never read, never written');

    final fresh = MemoryLocalPrefs();
    expect(on(_Phone('fr'), prefs: fresh).locale, const Locale('fr'));
    await pumpEventQueue();
    expect(fresh.localeCode, isNull);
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
}
