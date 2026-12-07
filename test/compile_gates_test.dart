import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The backup file and Sentry are compile-time gates: a build with
/// BACKUP_FILE=false (every iPhone build) or without a SENTRY_DSN never
/// reaches their code, so it's left out of the binary, not just hidden. The
/// compiler drops what only a false constant leads to; these keep every way
/// in behind the constant.
void main() {
  String read(String path) => File(path).readAsStringSync();
  final lib = [
    for (final f in Directory('lib').listSync(recursive: true))
      if (f is File && f.path.endsWith('.dart')) f.path.replaceAll('\\', '/'),
  ];

  test('the constants read the defines at compile time', () {
    final config = read('lib/core/app_config.dart');
    expect(
      config,
      contains(
        "const bool kBackupFileBuilt = bool.fromEnvironment(\n"
        "  'BACKUP_FILE',\n"
        "  defaultValue: true,\n"
        ");",
      ),
    );
    expect(
      config,
      contains("const bool kSentryBuilt = String.fromEnvironment('SENTRY_DSN') != '';"),
    );
    expect(config, contains('backupFileEnabled: kBackupFileBuilt,'));
  });

  test('the backup screens are reached only through routes behind the '
      'constant', () {
    final router = read('lib/router.dart');
    final screens = RegExp(r'\b(BackupScreen|RestoreScreen)\(\)');
    final uses = screens.allMatches(router).toList();
    expect(uses, hasLength(3), reason: 'Me backup and restore, onboarding');
    for (final use in uses) {
      final before = router.substring(0, use.start);
      final gate = before.lastIndexOf('if (kBackupFileBuilt)');
      expect(gate, greaterThan(0), reason: use[0]);
      // Nothing closes the gated element between the gate and the screen.
      final between = before.substring(gate);
      expect(between, isNot(contains('],')), reason: use[0]);
      expect(between.length, lessThan(400), reason: use[0]);
    }
    expect(
      read('lib/features/me/backup_screens.dart'),
      contains('kBackupFileBuilt && ConfigScope.of(context).backupFileEnabled'),
    );
    // Elsewhere, only whether they're offered: never a screen or the flow.
    for (final path in lib) {
      if (path == 'lib/router.dart' ||
          path == 'lib/features/me/backup_screens.dart' ||
          path.startsWith('lib/backup/')) {
        continue;
      }
      for (final m in RegExp(
        r"^import '[^']*backup_screens\.dart'([^;]*);",
        multiLine: true,
      ).allMatches(read(path))) {
        expect(
          m[1]!.trim(),
          matches(r'^show (backupOffered|restoreOffered)(, (backupOffered|restoreOffered))?$'),
          reason: path,
        );
      }
    }
  });

  test('the encryption is reached only from the backup screens and flow', () {
    for (final path in lib) {
      final text = read(path);
      if (path != 'lib/features/me/backup_screens.dart' &&
          path != 'lib/backup/backup_flow.dart') {
        expect(
          text,
          isNot(contains(RegExp(r"^import '[^']*backup_flow\.dart'", multiLine: true))),
          reason: path,
        );
        // Others take only its errors, never what seals or opens a file.
        for (final m in RegExp(
          r"^import '[^']*backup_file\.dart'([^;]*);",
          multiLine: true,
        ).allMatches(text)) {
          expect(m[1]!.trim(), startsWith('show '), reason: path);
        }
      }
      // Dart's own encryption: one file, reached only through
      // backup_file.dart (the flow's import, on Android's path).
      if (path != 'lib/backup/backup_crypto_dart.dart') {
        expect(
          text,
          isNot(contains("import 'package:cryptography/")),
          reason: path,
        );
      }
      if (path != 'lib/backup/backup_file.dart') {
        expect(
          text,
          isNot(contains(RegExp(r"^(import|export) '[^']*backup_crypto_dart\.dart'", multiLine: true))),
          reason: path,
        );
      }
      // The iPhone's native path, only from the flow's hooks.
      if (path != 'lib/backup/backup_flow.dart') {
        expect(
          text,
          isNot(contains(RegExp(r"^import '[^']*backup_native\.dart'", multiLine: true))),
          reason: path,
        );
      }
    }
  });

  test('Sentry is started only behind the constant', () {
    final main = read('lib/main.dart');
    final init = main.indexOf('SentryFlutter.init(');
    expect(init, greaterThan(0));
    expect('SentryFlutter.init('.allMatches(main), hasLength(1));
    final gate = main.lastIndexOf('if (kSentryBuilt) {', init);
    expect(gate, greaterThan(0));
    expect(main.substring(gate, init), isNot(contains('\n  }\n')));
    for (final path in lib) {
      if (path == 'lib/main.dart' || path.startsWith('lib/core/sentry_')) {
        continue;
      }
      expect(read(path), isNot(contains('sentry_flutter')), reason: path);
      expect(read(path), isNot(contains('sentry_setup.dart')), reason: path);
    }
  });
}
