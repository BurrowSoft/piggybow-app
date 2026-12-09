import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_lock.dart';
import '../../core/button_label.dart';
import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../l10n/platform_text.dart';
import '../../session/session_scope.dart';
import '../lock/lock_screen.dart';
import '../shell/piggybow_back.dart';

/// Me → App lock (plan §3.11): off until turned on; on → a PIN (twice), then
/// biometrics if the phone has them; "Lock after". A forgotten PIN has a way
/// back (the phone's own screen lock, or erase), so turning it on needs no
/// warning.
class MeAppLockSection extends StatefulWidget {
  const MeAppLockSection({super.key});

  @override
  State<MeAppLockSection> createState() => _MeAppLockSectionState();
}

class _MeAppLockSectionState extends State<MeAppLockSection> {
  /// Asked once, so a rebuild doesn't flash the general words.
  Future<BiometricKind>? _kind;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _kind ??= context.services.appLock?.biometrics.kind();
  }

  @override
  Widget build(BuildContext context) {
    final lock = context.services.appLock;
    if (lock == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: lock,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          TestId(
            'me-app-lock',
            selected: lock.enabled,
            child: FocusRing(builder: (_, focus) => SwitchListTile(
              focusNode: focus,
              value: lock.enabled,
              title: Text(l10n.meAppLock),
              subtitle: FutureBuilder<BiometricKind>(
                future: _kind,
                builder: (context, kind) =>
                    Text(
                      lockHintLabel(
                        l10n,
                        kind.data,
                        Theme.of(context).platform,
                      ),
                    ),
              ),
              contentPadding: EdgeInsets.zero,
              onChanged: (on) async {
                // Off asks first: the PIN, or the fingerprint or face.
                if (!on) {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => LockOffPage(lock: lock)),
                  );
                  return;
                }
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => PinSetupPage(lock: lock)),
                );
              },
            )),
          ),
          if (lock.enabled) ...[
            // Change PIN: the current one, then the new one twice. Before
            // it, changing meant turning the lock off and on again.
            TestId(
              'me-lock-change',
              button: true,
              child: FocusRing(builder: (_, focus) => ListTile(
                focusNode: focus,
                title: WholeWordsText(l10n.meLockChangePin),
                contentPadding: EdgeInsets.zero,
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => PinChangePage(lock: lock)),
                ),
              )),
            ),
            FutureBuilder<bool>(
              future: lock.biometrics.available(),
              builder: (context, snap) => snap.data == true
                  ? TestId(
                      'me-lock-biometrics',
                      selected: lock.biometricsOn,
                      child: FocusRing(builder: (_, focus) => SwitchListTile(
                        focusNode: focus,
                        value: lock.biometricsOn,
                        title: FutureBuilder<BiometricKind>(
                          future: _kind,
                          builder: (context, kind) =>
                              Text(
                                lockUseLabel(
                                  l10n,
                                  kind.data,
                                  Theme.of(context).platform,
                                ),
                              ),
                        ),
                        contentPadding: EdgeInsets.zero,
                        onChanged: (on) => lock.setBiometrics(on: on),
                      )),
                    )
                  : const SizedBox.shrink(),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.meLockAfter,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            RadioGroup<LockAfter>(
              groupValue: lock.lockAfter,
              onChanged: (v) {
                if (v != null) lock.setLockAfter(v);
              },
              child: Column(
                children: [
                  for (final (v, label) in [
                    (LockAfter.immediately, l10n.lockImmediately),
                    (LockAfter.oneMinute, l10n.lock1Min),
                    (LockAfter.fiveMinutes, l10n.lock5Min),
                  ])
                    TestId(
                      'me-lock-after-${v.name}',
                      button: true,
                      selected: lock.lockAfter == v,
                      child: RadioListTile<LockAfter>(
                        value: v,
                        title: WholeWordsText(label),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A PIN twice, then (if available) one biometric check to turn it on.
class PinSetupPage extends StatelessWidget {
  const PinSetupPage({super.key, required this.lock});

  final AppLock lock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return TestId.container(
      'pin-setup-screen',
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(l10n.meAppLock),
          leadingWidth: 64,
          leading: PiggybowBack(
            id: 'pin-setup-back',
            to: l10n.meLock,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: NewPinPad(
              onChosen: (pin) async {
                final navigator = Navigator.of(context);
                await lock.setPin(pin);
                if (await lock.biometrics.available() &&
                    await lock.biometrics.authenticate(
                      l10n.lockBiometricReason,
                    )) {
                  await lock.setBiometrics(on: true);
                }
                if (context.mounted) navigator.pop();
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Me → App lock → Change PIN: the current PIN, then the new one twice, then
/// back to Me with "PIN changed.". Forgot PIN only for a damaged stored PIN
/// ([CurrentPinStep]): its screen-lock pass skips to the new PIN. Wrong
/// current PINs count toward the lock screen's own wait, both ways
/// ([AppLock.checkPin]), so this is no way around it.
class PinChangePage extends StatefulWidget {
  const PinChangePage({super.key, required this.lock});

  final AppLock lock;

  @override
  State<PinChangePage> createState() => _PinChangePageState();
}

class _PinChangePageState extends State<PinChangePage> {
  /// The current PIN was right: the new one next.
  bool _checked = false;

  Future<void> _chosen(String pin) async {
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await widget.lock.setPin(pin);
    if (!mounted) return;
    navigator.pop();
    messenger?.showSnackBar(SnackBar(content: Text(l10n.lockPinChanged)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return TestId.container(
      'pin-change-screen',
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(l10n.meLockChangePin),
          leadingWidth: 64,
          leading: PiggybowBack(
            id: 'pin-change-back',
            to: l10n.meLock,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: _checked
                ? NewPinPad(onChosen: _chosen)
                : CurrentPinStep(
                    lock: widget.lock,
                    onRight: () => setState(() => _checked = true),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The current PIN, asked before a change to the lock (Change PIN; turning
/// it off next). Its wrong tries count with the lock screen's ([AppLock.checkPin])
/// and share its wait, which it counts down; "couldn't check" is never a
/// wrong try. [onRight] runs once the PIN is right.
///
/// A stored PIN this app can't read ([AppLock.pinDamaged]) would leave it at
/// "couldn't check" for good, so then, and only then, it shows the lock
/// screen's "Forgot PIN?" (F-PIN-CORRUPT-INAPP): the same dialog, and
/// [onRight] once the phone's own screen lock passes; or erase and start
/// over.
class CurrentPinStep extends StatefulWidget {
  const CurrentPinStep({
    super.key,
    required this.lock,
    required this.onRight,
    this.extra,
  });

  final AppLock lock;
  final VoidCallback onRight;

  /// Shown above the pad (the fingerprint or face button).
  final Widget? extra;

  @override
  State<CurrentPinStep> createState() => _CurrentPinStepState();
}

class _CurrentPinStepState extends State<CurrentPinStep> {
  String? _error;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _startTick();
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

  Future<void> _current(String pin) async {
    final lock = widget.lock;
    final ok = await lock.checkPin(pin);
    if (!mounted) return;
    if (ok) {
      widget.onRight();
      return;
    }
    final l10n = AppLocalizations.of(context);
    setState(() {
      // As on the lock screen: not a wrong attempt when it couldn't be
      // checked; the countdown instead of "Wrong PIN" once it waits.
      _error = lock.pinDamaged
          ? l10n.lockPinUnreadable
          : lock.couldNotCheck
          ? l10n.lockReadRetry
          : lock.waitRemaining == null
          ? l10n.lockWrongPin
          : null;
    });
    _startTick();
  }

  /// Forgot PIN, as on the lock screen; the screen lock's pass counts as
  /// the right PIN here.
  Future<void> _forgot() => forgotPin(
    context,
    widget.lock,
    context.readSession,
    inApp: true,
    screenLock: (reason) async {
      final ok = await widget.lock.checkScreenLock(reason);
      if (ok && mounted) widget.onRight();
      return ok;
    },
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final wait = widget.lock.waitRemaining;
    final pad = PinPad(
      title: l10n.lockChangeCurrent,
      enabled: wait == null,
      error: wait != null ? l10n.lockWait(waitSeconds(wait)) : _error,
      onDone: _current,
      length: widget.lock.pinLength,
      extra: widget.extra,
    );
    if (!widget.lock.pinDamaged) return pad;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        pad,
        const SizedBox(height: 16),
        TestId(
          'pin-forgot',
          button: true,
          child: TextButton(
            onPressed: _forgot,
            child: ButtonLabel(l10n.lockForgot),
          ),
        ),
      ],
    );
  }
}

/// Me → App lock → the switch turned off: the current PIN first, or the
/// fingerprint or face when they're on (asked once as the page shows, and
/// again from the button). Then the lock is cleared, and back on the App
/// lock page "App lock is off.". Back, or a failed check, changes nothing.
/// Wrong PINs count with the lock screen's and share its wait
/// ([CurrentPinStep]). Forgot PIN only for a damaged stored PIN: its
/// screen-lock pass turns the lock off, as the right PIN does.
class LockOffPage extends StatefulWidget {
  const LockOffPage({super.key, required this.lock});

  final AppLock lock;

  @override
  State<LockOffPage> createState() => _LockOffPageState();
}

class _LockOffPageState extends State<LockOffPage> {
  late final Future<BiometricKind> _kind = widget.lock.biometrics.kind();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    if (widget.lock.biometricsOn) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _biometrics());
    }
  }

  Future<void> _biometrics() async {
    if (!mounted) return;
    final reason = AppLocalizations.of(context).lockOffTitle;
    if (await widget.lock.checkBiometrics(reason)) await _off();
  }

  Future<void> _off() async {
    if (_done || !mounted) return;
    _done = true;
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await widget.lock.clear();
    if (!mounted) return;
    navigator.pop();
    messenger?.showSnackBar(SnackBar(content: Text(l10n.lockOffDone)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final lock = widget.lock;
    return TestId.container(
      'lock-off-screen',
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(l10n.lockOffTitle),
          leadingWidth: 64,
          leading: PiggybowBack(
            id: 'lock-off-back',
            to: l10n.meLock,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: CurrentPinStep(
              lock: lock,
              onRight: _off,
              extra: lock.biometricsOn
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TestId(
                        'lock-off-biometrics',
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
          ),
        ),
      ),
    );
  }
}
