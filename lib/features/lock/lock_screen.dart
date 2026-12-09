import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/app_lock.dart';
import '../../core/button_label.dart';
import '../../core/button_pair.dart';
import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../core/system_bars.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../l10n/platform_text.dart';
import '../../lock_rules/lock_rules.dart';
import '../../session/app_session.dart';
import '../../theme/theme.dart';
import '../me/delete_dialogs.dart';

/// The seconds a wait shows: rounded up, so a wait of exactly 30 s reads
/// 30, and 29.4 s left reads 30 too (F-WAIT-ROUND).
int waitSeconds(Duration wait) =>
    (wait.inMicroseconds + Duration.microsecondsPerSecond - 1) ~/
    Duration.microsecondsPerSecond;

/// The PIN's dots and a 12-key pad (digits, delete, OK). [onDone] gets the
/// typed PIN when OK is pressed with 4–6 digits, or as soon as the
/// [length]th digit is typed when the PIN's length is known
/// (F-PIN-AUTOSUBMIT). While [onDone] runs the pad takes no digit and no
/// OK, so nothing is checked twice and nothing typed then is kept.
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.title,
    required this.onDone,
    this.error,
    this.enabled = true,
    this.extra,
    this.length,
  });

  final String title;

  /// The PIN's length when it's known (4–6): that many dots, and the PIN is
  /// checked as its last digit is typed. Null: 6 dots, and OK checks it.
  final int? length;
  final Future<void> Function(String pin) onDone;
  final String? error;
  final bool enabled;

  /// Shown above the pad (the biometrics button on the lock screen).
  final Widget? extra;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';

  /// The pad's own focus (F-KEY-1), taken as it shows, even from a control
  /// that had it when the app locked (a note typed into).
  final FocusNode _focus = FocusNode(debugLabel: 'pin-pad', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_focus.hasFocus) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// OK with fewer than 4 digits: pinTooShort under the
  /// dots until the next key.
  bool _tooShort = false;

  /// [PinPad.onDone] is running: digits and OK do nothing until it's done.
  bool _checking = false;

  void _type(String d) {
    if (!widget.enabled || _checking || _pin.length >= (widget.length ?? 6)) {
      return;
    }
    setState(() {
      _pin += d;
      _tooShort = false;
    });
    if (_pin.length == widget.length) unawaited(_submit());
  }

  void _delete() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _tooShort = false;
    });
  }

  /// Typed on a keyboard (F-KEY-1): a digit types it, Backspace or Delete
  /// takes one off, and Enter is OK while the pad itself has the focus.
  /// While one of its keys has the focus, Enter and Space use that key, as
  /// they do any button: the event goes on to the app's shortcuts.
  KeyEventResult _key(FocusNode pad, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final digit = _digitOf(event);
    if (digit != null) {
      _type(digit);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      _delete();
      return KeyEventResult.handled;
    }
    if (pad.hasPrimaryFocus &&
        event is KeyDownEvent &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      unawaited(_ok());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The digit [event] types: its character (any layout), or a digit or
  /// number pad key.
  static String? _digitOf(KeyEvent event) {
    final c = event.character;
    if (c != null && c.length == 1 && c.codeUnitAt(0) >= 0x30 && c.codeUnitAt(0) <= 0x39) {
      return c;
    }
    return _digitKeys[event.logicalKey];
  }

  static final _digitKeys = {
    for (var i = 0; i < 10; i++) ...{
      LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + i): '$i',
      LogicalKeyboardKey(LogicalKeyboardKey.numpad0.keyId + i): '$i',
    },
  };

  Future<void> _ok() async {
    if (!widget.enabled || _checking) return;
    if (_pin.length < 4) {
      setState(() => _tooShort = true);
      return;
    }
    if (!AppLock.validPin(_pin)) return;
    await _submit();
  }

  Future<void> _submit() async {
    final pin = _pin;
    setState(() {
      _pin = '';
      _checking = true;
    });
    try {
      await widget.onDone(pin);
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      } else {
        _checking = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.palette;
    final text = Theme.of(context).textTheme;
    // The key's own node is all a screen reader gets (its InkWell is
    // excluded, so the digit isn't read twice): it carries the tap itself,
    // or TalkBack has nothing to press (F-PINPAD-A11Y). During the wait the
    // digits and OK are off, and say so; Delete always works.
    Widget key(
      String id,
      Widget child,
      VoidCallback onTap,
      String label, {
      bool? on,
    }) {
      final enabled = on ?? widget.enabled;
      return TestId(
        id,
        button: true,
        child: Semantics(
          label: label,
          enabled: enabled,
          onTap: enabled ? onTap : null,
          excludeSemantics: true,
          child: SizedBox.square(
            dimension: 72,
            // The ring round the key (F3).
            child: FocusRing(
              shape: FocusRingShape.circle,
              insets: EdgeInsets.zero,
              builder: (_, focus) => Material(
                color: palette.pillBackground,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  focusNode: focus,
                  onTap: onTap,
                  child: Center(child: child),
                ),
              ),
            ),
          ),
        ),
      );
    }
    // Three 72 dp keys a row with up to 10 dp either side; on a narrow
    // screen (320 dp, 200% text) the gaps shrink, never the keys.
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = constraints.maxWidth.isFinite
            ? ((constraints.maxWidth - 3 * 72) / 6).clamp(2.0, 10.0)
            : 10.0;
        // The pad's own focus, for typed digits (F-KEY-1): taken as it shows
        // ([_focus]); Tab goes on to its keys, never stops on it.
        return Focus(
          focusNode: _focus,
          // Nothing for a screen reader: its keys are what it reads, as
          // before; the pad itself is no stop.
          includeSemantics: false,
          onKeyEvent: _key,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title,
              style: text.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            // The count only, never the digits, in words (F-PINPAD-A11Y):
            // "2 of 4 digits" when the PIN's length is known, else "2
            // digits" (a new PIN's first entry, an older PIN: never "of 6").
            // It starts with the count: test flows read that.
            TestId(
              'pin-dots',
              child: Semantics(
                label: widget.length == null
                    ? l10n.pinDotsCount(_pin.length)
                    : l10n.pinDotsOf(_pin.length, widget.length!),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < (widget.length ?? 6); i++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length ? palette.accent : null,
                          border: Border.all(color: palette.mutedText),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // At least 44 dp so the pad doesn't jump; taller when a long message
            // wraps at large text.
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Center(
                child: (_tooShort ? l10n.pinTooShort : widget.error) == null
                    ? null
                    : TestId(
                        'pin-error',
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _tooShort ? l10n.pinTooShort : widget.error!,
                            // Centred, like the rest of the screen, on one
                            // line or two.
                            textAlign: TextAlign.center,
                            style: text.bodyMedium?.copyWith(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            ?widget.extra,
            for (final row in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final d in row)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: gap),
                        child: key(
                          'pin-key-$d',
                          Text(d, style: text.headlineSmall),
                          () => _type(d),
                          d,
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gap),
                    child: key(
                      'pin-key-delete',
                      const Icon(Icons.backspace_outlined),
                      _delete,
                      l10n.lockDelete,
                      on: true,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gap),
                    child: key(
                      'pin-key-0',
                      Text('0', style: text.headlineSmall),
                      () => _type('0'),
                      '0',
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gap),
                    child: key(
                      'pin-key-ok',
                      Icon(Icons.check_rounded, color: palette.accent),
                      _ok,
                      MaterialLocalizations.of(context).okButtonLabel,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        );
      },
    );
  }
}

/// A new PIN, typed twice: [onChosen] gets it once both match; a mismatch
/// starts over. Me → App lock uses it to turn the lock on, and Forgot PIN
/// after the phone's own screen lock let the person in.
class NewPinPad extends StatefulWidget {
  const NewPinPad({super.key, required this.onChosen});

  final Future<void> Function(String pin) onChosen;

  @override
  State<NewPinPad> createState() => _NewPinPadState();
}

class _NewPinPadState extends State<NewPinPad> {
  String? _first;
  String? _error;

  Future<void> _done(String pin) async {
    final l10n = AppLocalizations.of(context);
    if (_first == null) {
      setState(() {
        _first = pin;
        _error = null;
      });
      return;
    }
    if (pin != _first) {
      setState(() {
        _first = null;
        _error = l10n.lockPinMismatch;
      });
      return;
    }
    await widget.onChosen(pin);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PinPad(
      // A new pad per step (the typed digits start empty).
      key: ValueKey(_first == null),
      title: _first == null ? l10n.lockSetPin : l10n.lockConfirmPin,
      error: _error,
      onDone: _done,
      // The confirm step knows the length: checked at its last digit. The
      // first entry is OK only (any length 4–6).
      length: _first?.length,
    );
  }
}


/// Over the whole app while locked: the PIN pad, biometrics when on (asked
/// for once as it shows), and "Forgot PIN?" (plan §3.11, decision 19): the
/// phone's own screen lock, then a new PIN; or, behind a second confirm,
/// erase and start over. It sits above the app's Navigator, so it has its
/// own, for its dialogs.
class LockScreen extends StatelessWidget {
  const LockScreen({super.key, required this.lock, required this.session});

  final AppLock lock;
  final AppSession session;

  @override
  Widget build(BuildContext context) => TestId.container(
    'lock-screen',
    child: Navigator(
      onGenerateRoute: (_) => PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => _LockBody(lock: lock, session: session),
      ),
    ),
  );
}

class _LockBody extends StatefulWidget {
  const _LockBody({required this.lock, required this.session});

  final AppLock lock;
  final AppSession session;

  @override
  State<_LockBody> createState() => _LockBodyState();
}

class _LockBodyState extends State<_LockBody> {
  String? _error;
  Timer? _tick;

  late final Future<BiometricKind> _kind = widget.lock.biometrics.kind();

  @override
  void initState() {
    super.initState();
    _startTick();
    if (widget.lock.biometricsOn) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _biometrics());
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Re-renders the wait countdown each second while it runs.
  void _startTick() {
    _tick?.cancel();
    if (widget.lock.waitRemaining == null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {});
      if (widget.lock.waitRemaining == null) t.cancel();
    });
  }

  Future<void> _biometrics() async {
    if (!mounted) return;
    await widget.lock.unlockWithBiometrics(
      AppLocalizations.of(context).lockBiometricReason,
    );
  }

  Future<void> _pin(String pin) async {
    final ok = await widget.lock.unlockWithPin(pin);
    if (!mounted || ok) return;
    final l10n = AppLocalizations.of(context);
    setState(
      // A stored PIN that can't be read says so (Forgot PIN is the way
      // out); one that couldn't be checked just now (a locked iPhone): not a
      // wrong attempt, so no "Wrong PIN".
      () => _error = widget.lock.pinDamaged
          ? l10n.lockPinUnreadable
          : widget.lock.couldNotCheck
          ? l10n.lockReadRetry
          : widget.lock.waitRemaining == null
          ? l10n.lockWrongPin
          : null,
    );
    _startTick();
  }

  /// Forgot PIN: the phone's own screen lock first when it has one, then a
  /// new PIN; erase only as the other way, behind a second confirm.
  Future<void> _forgot() => forgotPin(
    context,
    widget.lock,
    widget.session,
    // A pass shows the new-PIN pad (AppLock.mayResetPin).
    screenLock: widget.lock.verifyWithScreenLock,
  );

  /// The PIN pad. While Forgot PIN's erase runs it stays, still, with
  /// nothing to tap: the erase takes a moment, and its "Not everything was
  /// erased" shows over it.
  Widget _enterPin(AppLocalizations l10n) {
    final lock = widget.lock;
    final wait = lock.waitRemaining;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PinPad(
          title: l10n.lockEnterPin,
          enabled: wait == null && !lock.erasing,
          error: wait != null ? l10n.lockWait(waitSeconds(wait)) : _error,
          onDone: _pin,
          length: lock.pinLength,
          extra: lock.biometricsOn
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TestId(
                    'lock-biometrics',
                    button: true,
                    child: FutureBuilder(
                      future: _kind,
                      builder: (context, kind) => IconButton.filledTonal(
                        onPressed: _biometrics,
                        tooltip: lockUseLabel(
                          l10n,
                          kind.data,
                          Theme.of(context).platform,
                        ),
                        icon: Icon(
                          kind.data == BiometricKind.faceId
                              ? Icons.face_rounded
                              : Icons.fingerprint_rounded,
                        ),
                      ),
                    ),
                  ),
                )
              : null,
        ),
        const SizedBox(height: 16),
        TestId(
          'lock-forgot',
          button: true,
          child: TextButton(
            onPressed: lock.erasing ? null : _forgot,
            child: ButtonLabel(l10n.lockForgot),
          ),
        ),
      ],
    );
  }

  Widget _newPin(AppLocalizations l10n) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      NewPinPad(onChosen: widget.lock.resetPin),
      const SizedBox(height: 16),
      TestId(
        'lock-new-pin-cancel',
        button: true,
        child: TextButton(
          onPressed: widget.lock.cancelResetPin,
          child: ButtonLabel(l10n.cancel),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.palette;
    return ListenableBuilder(
      listenable: widget.lock,
      builder: (context, _) {
        final lock = widget.lock;
        return Material(
          color: palette.background,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: SvgPicture.asset(palette.logoAsset, height: 56),
                    ),
                    const SizedBox(height: 24),
                    if (lock.mayResetPin) _newPin(l10n) else _enterPin(l10n),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Forgot PIN (plan §3.11, decision 19): its dialog, then the phone's own
/// screen lock through [screenLock], or erase and start over. The lock screen
/// runs it, and so do Change PIN and Turn off app lock when the stored PIN is
/// damaged (F-PIN-CORRUPT-INAPP), each with its own [screenLock] and with
/// [inApp] set.
Future<void> forgotPin(
  BuildContext context,
  AppLock lock,
  AppSession session, {
  required Future<bool> Function(String reason) screenLock,
  bool inApp = false,
}) async {
  final l10n = AppLocalizations.of(context);
  final paths = forgotPinPaths(
    deviceHasScreenLock: await lock.biometrics.screenLockSet(),
  );
  if (!context.mounted) return;
  final choice = await showDialog<ForgotPinChoice>(
    context: context,
    builder: (_) => ForgotPinDialog(paths: paths, inApp: inApp),
  );
  if (!context.mounted) return;
  switch (choice) {
    case ForgotPinChoice.screenLock:
      await screenLock(l10n.lockBiometricReason);
    case ForgotPinChoice.erase:
      await _erase(context, lock, session, inApp: inApp);
    case null:
      break;
  }
}

/// Erase and start over: "Delete everything?" once more, then Delete
/// everything's own wipe. The journal goes first and the PIN only after
/// it (decision 67), so a journal that can't be erased keeps its lock. The
/// lock screen stays up until it's done; then onboarding starts, from O1.
/// [inApp] (Change PIN, Turn off app lock): the app is open, so no lock
/// screen goes up ([AppLock.erasing] would raise it over the app and hide
/// "Not everything was erased" under it); the wipe runs as Me's Delete
/// everything does.
Future<void> _erase(
  BuildContext context,
  AppLock lock,
  AppSession session, {
  required bool inApp,
}) async {
  final l10n = AppLocalizations.of(context);
  final services = context.services;
  final plus = services.plus;
  final sure = await confirmDeleteEverything(
    context,
    body: l10n.lockEraseBody,
    idPrefix: 'lock-erase',
    // As in Me: erasing never cancels the store's subscription.
    note: plus != null && plus.active
        ? PlusKeepsRunning(plus: plus, idPrefix: 'lock-erase')
        : null,
  );
  if (!sure || !context.mounted) return;
  if (inApp) {
    await wipeEverything(context, services, session, idPrefix: 'lock-erase');
    return;
  }
  lock.setErasing(on: true);
  try {
    await wipeEverything(context, services, session, idPrefix: 'lock-erase');
  } finally {
    lock.setErasing(on: false);
  }
}

/// What the person picked in Forgot PIN's dialog.
enum ForgotPinChoice { screenLock, erase }

/// Forgot PIN's dialog (plan §3.11): with a phone screen lock, that first
/// (the filled button) and erase as the secondary text button; without one,
/// erase only, saying why (decision 71). [inApp]: inside the open app the
/// screen lock confirms it's the person, and erase is the way "to fix
/// this", not "back in" (F-PIN-CORRUPT-INAPP).
class ForgotPinDialog extends StatelessWidget {
  const ForgotPinDialog({super.key, required this.paths, this.inApp = false});

  final ForgotPinPaths paths;
  final bool inApp;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final device = paths == ForgotPinPaths.deviceThenErase;
    // An iPhone's own lock is its passcode (platform_text.dart).
    final platform = Theme.of(context).platform;
    return AlertDialog(
      // Closer to the screen's edges than a standard dialog (16 dp, not 40),
      // so on a narrow phone at large text its labels wrap little and both
      // ways back stay readable (decision 71).
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      // One side padding, 16 dp, for the title, the body and the buttons, at
      // every text size: the dialog's own shrinks to a third at large text,
      // so the sides are ours and only the top and bottom are its own.
      titlePadding: const EdgeInsets.only(top: 24),
      contentPadding: const EdgeInsets.only(top: 16, bottom: 24),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      // At the largest text sizes its words outgrow a small screen.
      scrollable: true,
      // Whole words at large text: a dialog is narrow.
      title: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: WholeWordsText(
          l10n.lockForgotTitle,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: device
              ? [
                  Text(
                    inApp
                        ? lockForgotBodyDeviceInApp(l10n, platform)
                        : lockForgotBodyDevice(l10n, platform),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    inApp
                        ? l10n.lockForgotBodyEraseInApp
                        : l10n.lockForgotBodyErase,
                  ),
                ]
              : [
                  Text(
                    inApp
                        ? lockForgotBodyEraseOnlyInApp(l10n, platform)
                        : lockForgotBodyEraseOnly(l10n, platform),
                  ),
                ],
        ),
      ),
      actions: [
        // On one line when they fit; else full width, the main way back on
        // top, so the labels wrap little and both paths stay readable
        // (decision 71).
        ButtonRow(
          children: [
            TestId(
              'lock-forgot-cancel',
              button: true,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: ButtonLabel(l10n.cancel),
              ),
            ),
            TestId(
              'lock-forgot-erase',
              button: true,
              child: TextButton(
                onPressed: () =>
                    Navigator.of(context).pop(ForgotPinChoice.erase),
                child: ButtonLabel(l10n.lockForgotErase),
              ),
            ),
            if (device)
              TestId(
                'lock-forgot-device',
                button: true,
                child: FilledButton(
                  onPressed: () =>
                      Navigator.of(context).pop(ForgotPinChoice.screenLock),
                  child: ButtonLabel(lockForgotUseDevice(l10n, platform)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Wraps the app: the lock screen over everything while locked (and while
/// Forgot PIN's erase runs); a plain cover while the app is in the
/// background, so the app switcher's preview shows nothing. The lock belongs
/// to the phone, not to an account (decision 70). Both set the system bars
/// for their own background ([PageSystemBars]), whatever page is under them:
/// otherwise the status bar takes the style of that page's AppBar.
class LockGate extends StatefulWidget {
  const LockGate({
    super.key,
    required this.lock,
    required this.session,
    required this.child,
  });

  final AppLock? lock;
  final AppSession session;
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = widget.lock;
    // `on`, not `enabled`: a PIN still being stored counts (row 18).
    if (lock == null || !lock.on) return;
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        setState(() => _covered = true);
      case AppLifecycleState.paused:
        lock.wentAway();
        setState(() => _covered = true);
      case AppLifecycleState.resumed:
        lock.cameBack();
        setState(() => _covered = false);
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lock = widget.lock;
    if (lock == null) return widget.child;
    return ListenableBuilder(
      listenable: Listenable.merge([lock, widget.session]),
      builder: (context, _) {
        final showLock =
            lock.erasing || (lock.locked && widget.session.user != null);
        final covered = _covered && lock.on;
        final hidden = showLock || covered;
        return Stack(
          children: [
            // Under the lock or the cover the app is unreachable: not read
            // by TalkBack/VoiceOver, not tappable, not focusable (#50 review).
            ExcludeSemantics(
              excluding: hidden,
              child: IgnorePointer(
                ignoring: hidden,
                child: ExcludeFocus(excluding: hidden, child: widget.child),
              ),
            ),
            if (showLock)
              Positioned.fill(
                child: PageSystemBars(
                  child: LockScreen(lock: lock, session: widget.session),
                ),
              )
            else if (covered)
              Positioned.fill(
                child: PageSystemBars(
                  child: TestId.container(
                    'lock-cover',
                    child: ColoredBox(color: context.palette.background),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
