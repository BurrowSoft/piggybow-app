import 'dart:async' show Timer, unawaited;

import 'package:flutter/material.dart';

import '../../core/button_label.dart';
import '../../core/fit_text.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../l10n/platform_text.dart';
import '../../session/app_session.dart';
import '../plus/plus_entitlement.dart';
import 'me_actions.dart';

/// The two dialogs of Delete everything (plan §3.8, decision 67), shared by
/// Me and by Forgot PIN's erase (decision 70) so both say and do the same.
/// [idPrefix] names their buttons: `<prefix>-cancel`, `<prefix>-confirm`,
/// `<prefix>-failed-ok` and `<prefix>-retry`.

/// "Delete everything?" with [body], and [note] below it when there is one:
/// true when the person confirms.
Future<bool> confirmDeleteEverything(
  BuildContext context, {
  required String body,
  required String idPrefix,
  Widget? note,
}) async {
  final l10n = AppLocalizations.of(context);
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      // At the largest text sizes its words outgrow a small screen.
      scrollable: true,
      // Whole words at large text: a dialog is narrow.
      title: WholeWordsText(
        l10n.deleteAllTitle,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      content: note == null
          ? Text(body)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(body), const SizedBox(height: 12), note],
            ),
      actions: [
        TestId(
          '$idPrefix-cancel',
          button: true,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
        ),
        TestId(
          '$idPrefix-confirm',
          button: true,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.deleteAllConfirm),
          ),
        ),
      ],
    ),
  );
  return sure == true;
}

/// Delete everything's line while Plus is on: erasing the app's data never
/// cancels the store's subscription, so it says where to cancel it (the
/// store this phone buys from), with the store's own subscription page.
class PlusKeepsRunning extends StatelessWidget {
  const PlusKeepsRunning({super.key, required this.plus, required this.idPrefix});

  final PlusEntitlement plus;

  /// Names the link: `<prefix>-plus-manage`.
  final String idPrefix;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TestId.container(
          '$idPrefix-plus-line',
          child: Text(deleteAllPlusLine(l10n, plus.source)),
        ),
        TestId(
          '$idPrefix-plus-manage',
          button: true,
          child: TextButton(
            onPressed: plus.manage,
            child: ButtonLabel(l10n.plusManage),
          ),
        ),
      ],
    );
  }
}

/// The wipe ([deleteEverything]: the journal first, and only then the lock,
/// the prefs and the account). While a step failed, "Not everything was
/// erased" offers Try again, which runs every step again. True once all of
/// it is erased; false when the person stopped with a step still failing.
/// Meanwhile [_Deleting] covers the app, unless the lock screen already
/// does (the app lock erasing: Forgot PIN from the lock screen).
Future<bool> wipeEverything(
  BuildContext context,
  AppServices services,
  AppSession session, {
  required String idPrefix,
}) async {
  while (true) {
    // Forgot PIN from the lock screen: the lock screen covers the app already.
    final lockUp = services.appLock?.erasing ?? false;
    final erased = !lockUp
        ? await _whileDeleting(
            context,
            idPrefix,
            () => deleteEverything(services, session),
          )
        : await deleteEverything(services, session);
    if (erased) return true;
    if (!context.mounted) return false;
    final again = await _notEverythingErased(context, idPrefix);
    if (!again || !context.mounted) return false;
  }
}

/// How long the wipe runs before [_Deleting] shows: a quick one shows nothing.
const deletingShowsAfter = Duration(milliseconds: 300);

/// Runs [run] (the wipe) with [_Deleting] over the app: the page can't be
/// used meanwhile (Back and taps do nothing). It's gone before "Not
/// everything was erased", and before onboarding takes over (the router
/// moves on at its next frame, after this).
Future<T> _whileDeleting<T>(
  BuildContext context,
  String idPrefix,
  Future<T> Function() run,
) async {
  final route = PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (_, _, _) => PopScope(
      canPop: false,
      child: _Deleting(idPrefix: idPrefix),
    ),
  );
  unawaited(Navigator.of(context, rootNavigator: true).push(route));
  try {
    return await run();
  } finally {
    if (route.isActive) route.navigator?.removeRoute(route);
  }
}

/// "Deleting everything…" under a spinner, on a scrim, once the wipe has run
/// [deletingShowsAfter]; until then nothing shows. A screen reader says it
/// once, when it appears.
class _Deleting extends StatefulWidget {
  const _Deleting({required this.idPrefix});

  final String idPrefix;

  @override
  State<_Deleting> createState() => _DeletingState();
}

class _DeletingState extends State<_Deleting> {
  Timer? _show;
  var _shown = false;

  @override
  void initState() {
    super.initState();
    _show = Timer(deletingShowsAfter, () => setState(() => _shown = true));
  }

  @override
  void dispose() {
    _show?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = AppLocalizations.of(context).deleteAllWorking;
    return Stack(
      fit: StackFit.expand,
      children: [
        ModalBarrier(
          dismissible: false,
          // The dialogs' own barrier (showDialog's): busy, like a dialog.
          color: _shown
              ? DialogTheme.of(context).barrierColor ?? Colors.black54
              : Colors.transparent,
        ),
        if (_shown)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: TestId(
                '${widget.idPrefix}-deleting',
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: text,
                  child: ExcludeSemantics(
                    child: Material(
                      color: theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(28),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 16),
                              Text(
                                text,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Future<bool> _notEverythingErased(BuildContext context, String idPrefix) async {
  final l10n = AppLocalizations.of(context);
  final again = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      // At the largest text sizes its words outgrow a small screen.
      scrollable: true,
      title: WholeWordsText(
        l10n.deleteAllFailedTitle,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      content: Text(l10n.deleteAllFailedBody),
      actions: [
        TestId(
          '$idPrefix-failed-ok',
          button: true,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.ok),
          ),
        ),
        TestId(
          '$idPrefix-retry',
          button: true,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.deleteAllRetry),
          ),
        ),
      ],
    ),
  );
  return again == true;
}
