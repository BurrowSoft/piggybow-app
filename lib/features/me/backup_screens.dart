import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../backup/backup_format.dart';
import '../../backup/backup_flow.dart';
import '../../backup/backup_snapshot.dart';
import '../../core/app_config.dart';
import '../../core/fit_text.dart';
import '../../core/labeled_field.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../session/app_session.dart' show Routes;
import '../../session/session_scope.dart';
import '../../theme/theme.dart';
import '../onboarding/onboarding_screens.dart' show onboardedAtStart;

/// Whether this build offers the backup file at all (AppConfig: never a
/// release build until the privacy policy and Help describe it).
bool backupOffered(BuildContext context) =>
    kBackupFileBuilt && ConfigScope.of(context).backupFileEnabled;

/// Whether it offers restoring one: Android only in version 1 (Android to
/// Android, plan §9), with the picker in MainActivity.
bool restoreOffered(BuildContext context) =>
    backupOffered(context) && defaultTargetPlatform == TargetPlatform.android;

/// A password field for a backup: hidden unless shown, and the keyboard
/// neither learns it nor suggests (it's never stored or logged). Its label
/// is never cut off (LabeledField). Its id is a container, not a merge, so
/// TalkBack finds the field and its show/hide eye as two nodes: a merge
/// would fold the eye into the field, out of reach.
class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.id,
    required this.label,
    required this.controller,
    required this.shown,
    this.focusNode,
    this.autofocus = false,
    this.onSubmitted,
    this.toggle,
    this.newPassword = false,
  });

  final String id;
  final String label;
  final TextEditingController controller;
  final bool shown;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  /// The show/hide eye, on the first field.
  final Widget? toggle;

  /// A new backup's password: kept within what its key is made from
  /// ([backupPasswordMaxBytes]). Restoring takes any length, as older
  /// backups were made with any.
  final bool newPassword;

  @override
  Widget build(BuildContext context) => TestId.container(
    id,
    child: LabeledField(
      label: label,
      decoration: InputDecoration(suffixIcon: toggle),
      field: (decoration) => TextField(
        controller: controller,
        // What people type is ink, never the hint grey (decision 206).
        style: context.inputText,
        focusNode: focusNode,
        autofocus: autofocus,
        obscureText: !shown,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        inputFormatters: newPassword ? const [_PasswordBytesLimit()] : null,
        onSubmitted: onSubmitted,
        decoration: decoration,
      ),
    ),
  );
}

/// A new backup's password within [backupPasswordMaxBytes] (UTF-8, after
/// NFC): an edit past it is left out whole, so nothing typed is cut in the
/// middle.
class _PasswordBytesLimit extends TextInputFormatter {
  const _PasswordBytesLimit();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => backupPasswordBytes(newValue.text).length > backupPasswordMaxBytes
      ? oldValue
      : newValue;
}

/// A zero-width space: a line may break there, and nothing shows.
final _breakHere = String.fromCharCode(0x200B);

/// A file name ("piggybow-backup-2026-09-30.piggybow") is one long word: on
/// a narrow line it may break after its own - . and _, never inside a part.
String _breakable(String name) =>
    name.replaceAllMapped(RegExp('[-._]'), (m) => '${m[0]}$_breakHere');

class _ShowToggle extends StatelessWidget {
  const _ShowToggle({
    required this.id,
    required this.shown,
    required this.onChanged,
    this.again = false,
  });

  final String id;
  final bool shown;
  final ValueChanged<bool> onChanged;

  /// The same-password-again field's eye: its own words, so the two eyes
  /// differ in a screen reader's list of buttons, where no field is beside
  /// them.
  final bool again;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return TestId(
      id,
      button: true,
      child: IconButton(
        tooltip: switch ((shown, again)) {
          (false, false) => l10n.backupShowPassword,
          (true, false) => l10n.backupHidePassword,
          (false, true) => l10n.backupShowPasswordAgain,
          (true, true) => l10n.backupHidePasswordAgain,
        },
        icon: Icon(shown ? Icons.visibility_off : Icons.visibility),
        onPressed: () => onChanged(!shown),
      ),
    );
  }
}

/// A line under the fields: what went wrong, or what's happening.
class _Line extends StatelessWidget {
  const _Line(this.id, this.text, {this.error = false});

  final String id;
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TestId.container(
        id,
        child: Semantics(
          liveRegion: true,
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: error
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// The working state of a button: a small spinner and what it's doing.
class _Working extends StatelessWidget {
  const _Working(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox.square(
        dimension: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      const SizedBox(width: 12),
      Flexible(child: Text(text, textAlign: TextAlign.center)),
    ],
  );
}

/// Me → Back up to a file (feature 21): a password, the same again, the
/// hint, and the line that it can't be recovered; then the share sheet.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  bool _shown = false;

  /// The same-password-again field has its own eye (F-QA-5): each eye shows
  /// only its own field.
  bool _shownAgain = false;
  bool _busy = false;
  String? _error;

  /// How many receipt photos didn't fit in the file just shared (feature
  /// 43): the screen stays to say so, with Done.
  int? _leftOut;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _backUp() async {
    final l10n = AppLocalizations.of(context);
    final password = _password.text;
    final error = unorm.nfc(password).characters.length < backupMinPassword
        ? l10n.backupTooShort(backupMinPassword)
        : password != _again.text
        ? l10n.backupMismatch
        : null;
    setState(() {
      _error = error;
      _busy = error == null;
    });
    if (error != null) return;
    final services = context.services;
    final session = context.readSession;
    try {
      final made = await backUpToFile(services, session, password);
      if (!mounted) return;
      if (made.shared && made.photosLeftOut > 0) {
        // The oldest receipt photos didn't fit: said here, read out, and
        // Done goes back.
        setState(() {
          _busy = false;
          _leftOut = made.photosLeftOut;
        });
      } else if (made.shared) {
        context.pop();
      } else {
        // The sheet was dismissed: nothing went anywhere. The screen stays,
        // the password kept, with nothing to say.
        setState(() => _busy = false);
      }
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = l10n.backupNotMade;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final error = _error;
    final leftOut = _leftOut;
    return TestId.container(
      'backup-screen',
      child: Scaffold(
        appBar: AppBar(title: AppBarTitle(l10n.meBackup)),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Text(l10n.backupBody, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 12),
            // Right under what the password is for, so it's on screen at
            // the largest text, before any scrolling.
            TestId.container(
              'backup-no-recovery',
              child: Text(
                l10n.backupNoRecovery,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 16),
            _PasswordField(
              id: 'backup-password',
              newPassword: true,
              label: l10n.backupPassword,
              controller: _password,
              shown: _shown,
              autofocus: true,
              toggle: _ShowToggle(
                id: 'backup-show',
                shown: _shown,
                onChanged: (shown) => setState(() => _shown = shown),
              ),
            ),
            const SizedBox(height: 12),
            _PasswordField(
              id: 'backup-again',
              newPassword: true,
              label: l10n.backupPasswordAgain,
              controller: _again,
              shown: _shownAgain,
              onSubmitted: (_) => _busy ? null : _backUp(),
              toggle: _ShowToggle(
                id: 'backup-again-show',
                again: true,
                shown: _shownAgain,
                onChanged: (shown) => setState(() => _shownAgain = shown),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.backupHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            // What the file holds besides the journal: the receipt photos,
            // newest first, up to backupPhotosMaxBytes (left unsaid).
            TestId(
              'backup-photos-included',
              child: Text(
                l10n.backupPhotosIncluded,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (error != null)
              _Line('backup-error', error, error: true)
            else if (leftOut != null)
              _Line('backup-photos-left-out', l10n.backupPhotosLeftOut(leftOut)),
            const SizedBox(height: 24),
            if (leftOut != null)
              TestId(
                'backup-done',
                button: true,
                child: FilledButton(
                  onPressed: () => context.pop(),
                  child: Text(l10n.done, textAlign: TextAlign.center),
                ),
              )
            else
              TestId(
                'backup-go',
                button: true,
                child: FilledButton(
                  onPressed: _busy ? null : _backUp,
                  child: _busy
                      ? _Working(l10n.backupWorking)
                      : Text(l10n.backupAction, textAlign: TextAlign.center),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Restore from a file (feature 21), from Me or from the first screen
/// ("Moving from another phone?"): the file, its password, the whole of it
/// checked, then, over a journal with notes, a clear "Replace?"; then the
/// journal is back, and Done goes Home (onboarding follows the restored
/// journal).
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key});

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final _password = TextEditingController();
  final _focus = FocusNode();
  /// The picked file: its name, and its copy in the cache, deleted when
  /// another is picked, once it's restored, and when the screen closes.
  PickedBackup? _file;
  bool _shown = false;
  bool _busy = false;
  String? _error;
  BackupSnapshot? _restored;

  @override
  void dispose() {
    if (_file case final file?) unawaited(discardPicked(file.path));
    _password.dispose();
    _focus.dispose();
    super.dispose();
  }

  String _why(AppLocalizations l10n, Object error) => switch (error) {
    BackupWontOpen() => l10n.restoreWrongPassword,
    NotABackup() => l10n.restoreNotBackup,
    BackupTooNew() => l10n.restoreTooNew,
    // Only an iPhone says so: Android still opens version 1.
    BackupOlderVersion() => l10n.backupOlderVersion,
    _ => l10n.restoreNotDone,
  };

  Future<void> _choose() async {
    final l10n = AppLocalizations.of(context);
    try {
      final file = await BackupHooks.current.pickFile();
      if (file == null) return;
      if (!mounted) {
        unawaited(discardPicked(file.path));
        return;
      }
      final before = _file;
      setState(() {
        _file = file;
        _error = null;
      });
      _focus.requestFocus();
      // The copy no longer needed goes; nothing waits on it.
      if (before != null && before.path != file.path) {
        unawaited(discardPicked(before.path));
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = _why(l10n, error));
    }
  }

  Future<void> _restore() async {
    final l10n = AppLocalizations.of(context);
    final file = _file;
    if (file == null) return;
    final services = context.services;
    final session = context.readSession;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // All of it is opened and checked before anything is touched.
      final backup = await readBackup(file.path, _password.text);
      if (!mounted) return;
      final blank = await services.journal.isBlank();
      if (!mounted) return;
      if (!blank) {
        // Nothing turns while the person decides.
        setState(() => _busy = false);
        if (!await _confirmReplace(context) || !mounted) return;
        setState(() => _busy = true);
      }
      await restoreBackup(services, session, backup);
      // Restored: its copy isn't needed again, and nothing waits on it.
      unawaited(discardPicked(file.path));
      if (mounted) {
        setState(() {
          _busy = false;
          _restored = backup;
        });
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _why(l10n, error);
      });
      // The password stays, ready to be checked and tried again.
      _focus.requestFocus();
    }
  }

  Future<void> _done() async {
    final services = context.services;
    // The restored journal says whether onboarding is done.
    services.onboarded.value = await onboardedAtStart(services.journal);
    if (mounted) context.go(Routes.home);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final file = _file;
    final error = _error;
    final restored = _restored;
    return TestId.container(
      'restore-screen',
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(l10n.meRestore),
          automaticallyImplyLeading: restored == null,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: restored != null
              ? [
                  TestId.container(
                    'restore-done',
                    child: Text(
                      l10n.restoreDone,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (restored.prefs.reminderWasOn)
                    _Line('restore-reminder', l10n.restoreReminder),
                  const SizedBox(height: 24),
                  TestId(
                    'restore-finish',
                    button: true,
                    child: FilledButton(
                      onPressed: _done,
                      child: Text(l10n.done, textAlign: TextAlign.center),
                    ),
                  ),
                ]
              : [
                  Text(
                    file == null ? l10n.restoreChooseBody : l10n.restoreBody,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 16),
                  if (file != null) ...[
                    TestId.container(
                      'restore-file',
                      child: Semantics(
                        label: file.name,
                        child: ExcludeSemantics(
                          child: Text(
                            _breakable(file.name),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _PasswordField(
                      id: 'restore-password',
                      label: l10n.backupPassword,
                      controller: _password,
                      focusNode: _focus,
                      shown: _shown,
                      autofocus: true,
                      onSubmitted: (_) => _busy ? null : _restore(),
                      toggle: _ShowToggle(
                        id: 'restore-show',
                        shown: _shown,
                        onChanged: (shown) => setState(() => _shown = shown),
                      ),
                    ),
                  ],
                  if (error != null) _Line('restore-error', error, error: true),
                  const SizedBox(height: 24),
                  if (file == null)
                    TestId(
                      'restore-choose',
                      button: true,
                      child: FilledButton(
                        onPressed: _choose,
                        child: Text(
                          l10n.restoreChoose,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else ...[
                    TestId(
                      'restore-go',
                      button: true,
                      child: FilledButton(
                        onPressed: _busy ? null : _restore,
                        child: _busy
                            ? _Working(l10n.restoreWorking)
                            : Text(
                                l10n.restoreAction,
                                textAlign: TextAlign.center,
                              ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TestId(
                      'restore-other',
                      button: true,
                      child: TextButton(
                        onPressed: _busy ? null : _choose,
                        child: Text(
                          l10n.restoreOtherFile,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ],
        ),
      ),
    );
  }
}

/// "Replace everything?": true when the person confirms.
Future<bool> _confirmReplace(BuildContext context) async {
  final l10n = AppLocalizations.of(context);
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      // At the largest text sizes its words outgrow a small screen.
      scrollable: true,
      title: WholeWordsText(
        l10n.restoreReplaceTitle,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      content: TestId.container(
        'restore-replace-body',
        child: Text(l10n.restoreReplaceBody),
      ),
      actions: [
        TestId(
          'restore-replace-cancel',
          button: true,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
        ),
        TestId(
          'restore-replace',
          button: true,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.restoreReplace),
          ),
        ),
      ],
    ),
  );
  return sure == true;
}
