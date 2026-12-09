import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/launch_actions.dart';
import '../../core/services.dart';
import '../../journal/entry.dart';
import '../../journal/entry_draft.dart';
import '../../journal/journal_store.dart';
import '../../money/money.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../router.dart';
import '../../session/app_session.dart' show Routes;
import '../add/entry_sheet.dart';
import '../reminder/reminder_scheduler.dart';
import 'even_tab_bar.dart';
import 'tab_top.dart';

/// Bottom tabs: Home · Timeline · Summary · Me.
/// A pushed screen that needs the whole height asks the shell to hide its
/// bottom bar. Back stays. The screen sets it back when it no longer needs
/// it, and on dispose.
final shellBarHidden = ValueNotifier<bool>(false);

/// Whether Home is on screen: its tab the current one, and nothing over the
/// tabs (a goal's screen, the Add sheet, the paywall). Home shows a gentle
/// milestone that waits then (feature 31). The shell sets it as it builds;
/// [homeIsOnScreen] reads it live.
final homeOnScreen = ValueNotifier<bool>(false);

/// The shell on screen now, if any.
_HomeShellState? _liveShell;

/// Whether Home is on screen this moment (see [homeOnScreen]): read from the
/// shell's route as it stands, so a sheet just closed counts at once.
bool get homeIsOnScreen => _liveShell?._homeShown ?? false;

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _tabTop = {for (final tab in AppTab.values) tab: ValueNotifier(0)};

  ReminderScheduler? _reminders;
  LaunchActions? _launch;
  AppServices? _services;

  /// Back in front: an Add asked while the app was in the background is
  /// answered now (see [_addSpendAsked]).
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    shellBarHidden.addListener(_barChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reminders = _reminders = context.services.reminders;
      reminders.tapPending.addListener(_reminderTapped);
      // A start from a reminder, waiting since before the tabs were up.
      _reminderTapped();
      final launch = _launch = context.services.launchActions;
      launch.addSpendPending.addListener(_addSpendAsked);
      _lifecycle = AppLifecycleListener(onResume: _addSpendAsked);
      // A start from the shortcut, the same way.
      _addSpendAsked();
      final services = _services = context.services;
      services.pendingDraft.addListener(_draftWaiting);
      // A draft found at the start, the same way.
      _draftWaiting();
    });
  }

  /// The entry sheet a photo pick left when Android closed the app
  /// (restoreDraft): the sheet again, once, as it was typed and with its
  /// photo, and none over a sheet already up. With the lock on, the lock
  /// screen covers it until the person unlocks.
  void _draftWaiting() {
    final services = _services;
    final draft = services?.pendingDraft.value;
    if (!mounted || services == null || draft == null || entrySheetOpen) return;
    services.pendingDraft.value = null;
    unawaited(_openDraft(services, draft));
  }

  /// An edit whose entry was deleted meanwhile opens nothing: the draft
  /// goes, and the photos it picked, which no entry names.
  Future<void> _openDraft(AppServices services, EntryDraft draft) async {
    final journal = services.journal;
    final id = draft.editing;
    final editing = id == null ? null : await journal.entry(id);
    if (id != null && editing == null) {
      for (final photo in draft.picked) {
        await journal.discardPhoto(photo);
      }
      await journal.dropDraft();
      return;
    }
    if (!mounted) return;
    unawaited(showEntrySheet(context, start: draft.type, editing: editing, draft: draft, wantId: draft.wantId));
  }

  /// The home-screen shortcut, "Add a spend" (or Siri's): Home, then the
  /// Add sheet on Spent, once per use, and none over a sheet already up;
  /// Siri's with the amount said filled in. Nothing is saved until Save.
  /// Only while the app is in front: Siri can ask with the app in the
  /// background, and an Add answered there would wait, sheet open, for the
  /// next time the app is opened. It waits for [_lifecycle]'s resume
  /// instead, so its age (voiceAddFreshFor) is judged then.
  /// With the lock on, the lock screen covers it until the person unlocks.
  void _addSpendAsked() {
    final launch = _launch;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    if (!mounted || launch == null || !launch.takeAddSpend()) return;
    final said = launch.takeAddSpendAmount();
    if (entrySheetOpen) return;
    final journal = context.services.journal;
    GoRouter.of(context).go(Routes.home);
    // After the frame that shows Home, so the sheet opens over it.
    WidgetsBinding.instance.endOfFrame.then((_) async {
      final prefill = await _saidPrefill(said, journal);
      if (mounted && !entrySheetOpen) showEntrySheet(context, start: EntryType.spent, prefill: prefill);
    });
  }

  /// A reminder tapped: the Add sheet (plan §3.10), once per tap, so a
  /// shell built later (Delete everything, onboarding, then Home) never
  /// replays it; and none over a sheet already up. With the lock on, the
  /// lock screen covers it until the person unlocks.
  void _reminderTapped() {
    final reminders = _reminders;
    if (!mounted || reminders == null || !reminders.takeTap()) return;
    if (entrySheetOpen) return;
    showEntrySheet(context);
  }

  void _barChanged() {
    if (mounted) setState(() {});
  }

  /// The shell's own route: not current while something is over the tabs.
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _homeOnScreen();
  }

  @override
  void didUpdateWidget(HomeShell old) {
    super.didUpdateWidget(old);
    _homeOnScreen();
  }

  bool get _homeShown =>
      (_route?.isCurrent ?? true) &&
      widget.shell.currentIndex == AppTab.home.index;

  void _homeOnScreen() {
    _liveShell = this;
    homeOnScreen.value = _homeShown;
  }

  @override
  void dispose() {
    if (identical(_liveShell, this)) _liveShell = null;
    homeOnScreen.value = false;
    shellBarHidden.removeListener(_barChanged);
    _reminders?.tapPending.removeListener(_reminderTapped);
    _launch?.addSpendPending.removeListener(_addSpendAsked);
    _lifecycle?.dispose();
    _services?.pendingDraft.removeListener(_draftWaiting);
    for (final ping in _tabTop.values) {
      ping.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shell = widget.shell;
    return Scaffold(
      body: TabTopScope(pings: _tabTop, child: shell),
      // Always visible on the tabs and the screens pushed inside them;
      // hidden while the keyboard is up.
      bottomNavigationBar:
          MediaQuery.viewInsetsOf(context).bottom > 0 || shellBarHidden.value
          ? null
          : MediaQuery(
              // This context is outside the Scaffold, so its data still holds the
              // status-bar inset that the Scaffold removes for this slot: left
              // in, the bar grows by it and every tab ends short of the bar.
              data: MediaQuery.of(context).removePadding(removeTop: true),
              child: EvenTabBar(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: (index) {
                  final again = index == shell.currentIndex;
                  // A page open in the tab: this tap only goes back to the
                  // tab's page, which keeps its place.
                  final pagePushed =
                      shell.route.branches[index].navigatorKey.currentState
                          ?.canPop() ??
                      false;
                  shell.goBranch(
                    index,
                    // Tapping the current tab again returns to its first page,
                    initialLocation: again,
                  );
                  // and on that page, to its top.
                  if (again && !pagePushed) {
                    _tabTop[AppTab.values[index]]!.value++;
                  }
                },
                tabs: [
                  for (final tab in AppTab.values)
                    EvenTab(
                      id: tab.id,
                      icon: _icon(tab, selected: false),
                      selectedIcon: _icon(tab, selected: true),
                      label: tabLabel(l10n, tab),
                      semanticsLabel: tabLabel(l10n, tab),
                    ),
                ],
              ),
            ),
    );
  }

  static IconData _icon(AppTab tab, {required bool selected}) => switch (tab) {
    AppTab.home => selected ? Icons.home : Icons.home_outlined,
    AppTab.timeline =>
      selected ? Icons.view_timeline : Icons.view_timeline_outlined,
    AppTab.summary => selected ? Icons.insights : Icons.insights_outlined,
    AppTab.me => selected ? Icons.person : Icons.person_outline,
  };
}

/// A tab's name.
String tabLabel(AppLocalizations l10n, AppTab tab) => switch (tab) {
  AppTab.home => l10n.tabHome,
  AppTab.timeline => l10n.tabTimeline,
  AppTab.summary => l10n.tabSummary,
  AppTab.me => l10n.tabMe,
};

/// The amount said with Siri's "Add a spend", as the Add sheet's prefill:
/// read in the journal's currency as if typed into the amount field, with a
/// currency sign around it left out. None when nothing was said, or it isn't
/// an amount the field would take: the sheet then opens empty.
Future<EntryPrefill?> _saidPrefill(String? said, JournalStore journal) async {
  if (said == null) return null;
  final currency = await journal.currency();
  if (currency == null) return null;
  final minor = parseAmount(said.replaceAll(_currencySign, '').trim(), currency).minor;
  return minor == null ? null : EntryPrefill(amountMinor: minor, currency: currency);
}

final _currencySign = RegExp(r'\p{Sc}', unicode: true);
