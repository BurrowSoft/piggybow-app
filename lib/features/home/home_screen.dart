import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/action_snack.dart';
import '../../core/button_label.dart';
import '../../core/button_pair.dart';
import '../../core/chip_label.dart';
import '../../core/clock.dart' show Clock, wireDate;
import '../../core/day_label.dart';
import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/percent.dart';
import '../../core/plan_bar.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../core/time_text.dart';
import '../../data/models.dart' show ReminderTime;
import '../../goal/goal_progress.dart';
import '../../journal/category.dart';
import '../../journal/entry.dart';
import '../../journal/goal.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/money.dart';
import '../../pig/monthly_letter.dart';
import '../../pig/pig_face.dart';
import '../../pig/pig_mood.dart';
import '../../router.dart';
import '../../session/session_scope.dart';
import '../../summary/noted_days.dart';
import '../../summary/summary.dart';
import '../../summary/unfelt_yesterday.dart';
import '../../summary/year_review.dart' show reviewYearFor;
import '../../theme/theme.dart';
import '../../tips/pig_tips.dart';
import '../../tips/tips.dart';
import '../../challenges/challenges.dart' show ChallengeKind;
import '../../wants/want.dart';
import '../add/entry_sheet.dart';
import '../goal/rainbow.dart';
import '../pig/pig_view.dart';
import '../plus/plus_screen.dart';
import '../repeat/repeat_choice.dart';
import '../review/year_review_card.dart';
import '../shell/home_shell.dart' show homeIsOnScreen, homeOnScreen;
import '../shell/tab_top.dart';
import '../challenges/challenges_screen.dart';
import '../tips/tips_ui.dart';
import '../wants/wants_screen.dart';

/// The local hours at which Home reads again: the day's and the pig's night's
/// turns, and the hour the week card starts offering "Nothing today".
const _turnHours = [...Clock.turnHours, nothingTodayFrom];

/// Home (plan §3.2): the reminder offer after the first entry (until it's
/// answered), the pig and its line, the goal card, this week, today's idea,
/// and Add.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// What Home shows, read from the journal in one go.
class _HomeData {
  const _HomeData({
    required this.entries,
    required this.goals,
    required this.actives,
    required this.progress,
    required this.picks,
    required this.plan,
    required this.offerAway,
    required this.currency,
    required this.unfeltYesterday,
    required this.customs,
    required this.letter,
    required this.addedByRepeats,
    required this.yearReview,
    required this.nothingDays,
    this.dueWants = const [],
    this.challenge,
  });

  /// The gentle challenge on and its steps (feature 41); null when none.
  final ({ChallengeKind kind, int steps})? challenge;

  /// The wait list's wants due today or before (feature 35), the one due
  /// longest first: Home asks about one at a time.
  final List<Want> dueWants;

  /// What repeats added since "Added from your repeats" was last put away,
  /// newest first.
  final List<Entry> addedByRepeats;

  /// The days noted "Nothing today" (feature 27), YYYY-MM-DD.
  final Set<String> nothingDays;

  final List<Entry> entries;

  /// Your own categories by id, for their names (a built-in's is the app's).
  final Map<String, CustomCategory> customs;

  /// Up to three of yesterday's spends with no feeling yet, for "How did
  /// yesterday feel?"; empty when Me switched it off or "Not now" hid it today.
  final List<Entry> unfeltYesterday;
  final List<Goal> goals;

  /// The active goals, oldest first, and each one's progress by id.
  final List<Goal> actives;
  final Map<String, int> progress;
  final Set<HappyPick> picks;
  final int? plan;
  /// The reminder offer answered, or put away for today ("Not today").
  final bool offerAway;
  final String currency;

  /// The pig's letter about last month, in a month's first days; null when
  /// there's none to show.
  final MonthlyLetter? letter;

  /// The year whose review Home offers (feature 45), in its season and once
  /// the year holds its entries; null when there's none, or "Not now" put
  /// it away.
  final int? yearReview;
}

class _HomeScreenState extends State<HomeScreen> with ScrollsToTopOnTabTap {
  _HomeData? _data;
  AppServices? _services;

  /// "Another idea" picks, for the day they were picked on ([_readDay]): a
  /// new day starts on its own idea.
  int? _tip;
  String? _readDay;

  /// The day's written tip, while pig tips are on (A2 asks once a day and
  /// keeps the answer). Null: the built-in tip shows.
  WrittenTip? _written;

  /// The day a written tip was reported: no written tip for the rest of it
  /// (A2 keeps that too; this covers the moments before it has).
  String? _reportedDay;

  /// Home reads again at the next local turn (Clock.turnHours) and when the
  /// app comes back: what it shows depends on the phone's day and hour, not
  /// only on the journal.
  Timer? _turn;
  AppLifecycleListener? _lifecycle;

  /// Feature 7: the face Home showed just before this visit's Adds onto it.
  /// The pig's face never shows lower until the visit ends (lastAdd
  /// cleared), so a spend that leaves a pick unmet never drops it there and
  /// then.
  PigMood? _hold;

  /// Feature 7: the [worthMoment] after a "Worth it" spend closed onto Home,
  /// when the pig shows its delighted face.
  bool _moment = false;
  Timer? _momentEnd;

  @override
  AppTab get tab => AppTab.home;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final services = _services = context.services;
      services.journal.addListener(_load);
      services.localDay.addListener(_load);
      services.lastAdd.addListener(_lastAddChanged);
      services.justAdded.addListener(_added);
      services.lastMilestone.addListener(_rebuild);
      services.lastChallengeDone.addListener(_rebuild);
      homeOnScreen.addListener(_onScreenChanged);
      services.pigTips?.on.addListener(_loadTip);
      _lifecycle = AppLifecycleListener(onResume: _load);
      _load();
    });
  }

  @override
  void dispose() {
    _services?.journal.removeListener(_load);
    _services?.localDay.removeListener(_load);
    _services?.lastAdd.removeListener(_lastAddChanged);
    _services?.justAdded.removeListener(_added);
    _services?.lastMilestone.removeListener(_rebuild);
    _services?.lastChallengeDone.removeListener(_rebuild);
    homeOnScreen.removeListener(_onScreenChanged);
    _services?.pigTips?.on.removeListener(_loadTip);
    _lifecycle?.dispose();
    _turn?.cancel();
    _momentEnd?.cancel();
    super.dispose();
  }

  /// One timer to the next turn of the day in the phone's zone, set again
  /// after every read: Clock.turnHours, and 18:00, when the week card
  /// starts offering "Nothing today" (feature 27).
  void _armTurn() {
    final services = _services;
    if (services == null || !mounted) return;
    _turn?.cancel();
    _turn = Timer(
      services.clock.untilNextTurn(services.localDay.zone, hours: _turnHours),
      _load,
    );
  }

  /// lastAdd changed: the pig answers an Add, or the app went to the
  /// background (main.dart clears it) and the visit is over, its hold and
  /// moment with it.
  void _lastAddChanged() {
    if (!mounted) return;
    // An Add: once its sheet has closed, a milestone it reached shows.
    _milestonesAfterFrame();
    setState(() {
      if (_services?.lastAdd.value == null) {
        _hold = null;
        _moment = false;
        _momentEnd?.cancel();
      }
    });
  }

  /// Whether Home is the tab on screen: an Add sheet closing now closes onto
  /// it (Home's +, or the shortcut's sheet, which opens over Home). A sheet
  /// over another tab doesn't.
  bool get _onScreen {
    final shell = context
        .findAncestorWidgetOfExactType<StatefulNavigationShell>();
    return shell == null || shell.currentIndex == AppTab.home.index;
  }

  /// An Add from the Add sheet, as it closes (feature 7), over Home only:
  /// the face Home showed just before it holds for the rest of the visit,
  /// and "Worth it" brings the delighted face for [worthMoment]. Home's read
  /// of the new entry and this news come in either order, so the face
  /// before is worked out from what Home read without that entry (lastAdd
  /// is still the last Add's here).
  void _added() {
    final added = _services?.justAdded.value;
    final data = _data;
    if (added == null || !mounted || !_onScreen) return;
    setState(() {
      if (data != null) _hold = _shown(data, without: added.entryId).face;
      if (added.reaction == PigReaction.worth) {
        _moment = true;
        _momentEnd?.cancel();
        _momentEnd = Timer(worthMoment, _momentOver);
      }
    });
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// The moment's end: the week's face again, in one swap.
  void _momentOver() {
    if (mounted) setState(() => _moment = false);
  }

  /// What the pig shows over [data]: its mood from the week (plan §4.2), the
  /// night pig from 22:00, the reaction to what was just added (§4.4), and
  /// feature 7's face, never lower than [_hold], delighted during [moment].
  /// [without] leaves one entry out: the pig as it was before its Add.
  PigShown _shown(_HomeData data, {String? without, bool moment = false}) {
    final services = context.services;
    final day = pigMood(
      picks: data.picks,
      planMinor: data.plan,
      entries: [
        for (final e in data.entries)
          if (e.id != without)
            MoodEntry(
              type: e.type.id,
              // In the home currency (an amount in another one, converted).
              amountMinor: e.homeMinor,
              feeling: e.feeling?.id,
              localDate: e.localDate,
              createdAt: e.createdAt,
              auto: e.auto,
            ),
      ],
      // Every goal's stamps, ended ones too (the contract's rule 1, decision
      // 53): a band or reach from the last 24 h keeps its line after End.
      goals: [
        for (final g in data.goals)
          GoalMarks(
            name: g.name,
            bandReachedAt: g.bandReachedAt,
            reachedAt: g.reachedAt,
          ),
      ],
      now: services.clock.nowUtc(),
      today: services.localDay.todayWire,
    );
    return homePig(
      day,
      // 22:00 to 03:59 on the phone's clock, in its zone: the sleepy pig.
      night: isNight(services.clock.nowIn(services.localDay.zone).hour),
      lastAdd: services.lastAdd.value,
      milestone: services.lastMilestone.value,
      challengeDone: services.lastChallengeDone.value,
      nothingToday: data.nothingDays.contains(services.localDay.todayWire),
      hold: _hold,
      moment: moment,
    );
  }

  /// Nothing today (feature 27): today noted, with no money; the message's
  /// Undo takes it back (showActionSnack, F-UNDO-1: after a key, Undo puts
  /// the focus back on Nothing today).
  Future<void> _nothingToday() async {
    final services = context.services;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final store = services.journal;
    final day = services.localDay.todayWire;
    try {
      await store.markNothingDay(day);
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'nothing today',
        ),
      );
      messenger?.showSnackBar(SnackBar(content: Text(l10n.errGeneric)));
      return;
    }
    if (messenger == null) return;
    await showActionSnack(
      messenger,
      lines: [l10n.nothingTodaySnack],
      action: l10n.undo,
      onAction: () => store.unmarkNothingDay(day),
      focusAfter: const ActionSnackFocus(used: ['home-week-nothing']),
    );
  }

  Future<void> _load() async {
    final store = context.services.journal;
    final localDay = context.services.localDay;
    final entries = await store.entries();
    final goals = await store.goals();
    final actives = await store.activeGoals();
    // Yesterday on this phone (its own time zone): the person's own spends
    // with no feeling yet, three at most (unfeltYesterday).
    final today = localDay.today;
    final yesterday = wireDate(DateTime(today.year, today.month, today.day - 1));
    final ask = await store.yesterdayFeelOn() &&
        await store.yesterdayFeelHiddenOn() != localDay.todayWire;
    final unfelt = ask ? unfeltYesterday(entries, yesterday) : const <Entry>[];
    final currency = await store.currency() ?? 'USD';
    final seen = await store.repeatsSeenAt();
    final seenIds = await store.repeatsSeenIds();
    // The year in review: on the phone's day, with the year's entries.
    final reviewYear = reviewYearFor(today: today, entries: entries);
    final reviewHidden =
        reviewYear == null ? null : await store.yearReviewHidden();
    final data = _HomeData(
      addedByRepeats: [
        for (final e in entries)
          if (e.auto &&
              (seen == null || e.createdAt.isAfter(seen)) &&
              !seenIds.contains(e.id))
            e,
      ],
      entries: entries,
      goals: goals,
      actives: actives,
      progress: {for (final g in actives) g.id: await store.goalProgress(g)},
      picks: await store.picks(),
      plan: await store.planMinor(),
      offerAway: await store.reminderOfferAnswered() ||
          await store.reminderOfferLaterOn() == localDay.todayWire,
      currency: currency,
      unfeltYesterday: unfelt,
      customs: {for (final c in await store.customCategories()) c.id: c},
      letter: monthlyLetter(
        today: localDay.today,
        entries: entries,
        goals: goals,
        zone: localDay.zone,
        on: await store.lettersOn(),
        dismissed: await store.letterDismissed(),
        letGo: await store.letGoAmounts(),
      ),
      yearReview: reviewYear != null && reviewYear != reviewHidden
          ? reviewYear
          : null,
      nothingDays: await store.nothingDays(),
      dueWants: dueFirst(await store.wants(), localDay.todayWire),
      challenge: switch (await store.challengeProgress()) {
        final p? => (kind: p.challenge.kind, steps: p.steps),
        null => null,
      },
    );
    // A goal just reached is celebrated once (plan §3.4); an ended goal
    // never is.
    for (final g in goals) {
      if (g.status == GoalStatus.reached &&
          g.reachedAt != null &&
          !await store.celebrated(g.id)) {
        await store.markCelebrated(g.id);
        if (mounted) unawaited(context.push(GoalRoutes.done(g.id)));
        break;
      }
    }
    if (!mounted) return;
    final day = localDay.todayWire;
    setState(() {
      _data = data;
      if (_readDay != day) _tip = null;
      _readDay = day;
    });
    _armTurn();
    unawaited(_loadTip());
    unawaited(_milestones());
  }

  /// A check of the gentle milestones (feature 31) is running; another was
  /// asked for meanwhile.
  bool _checking = false;
  bool _checkAgain = false;

  /// Feature 31: a milestone that waits (however it was reached: an Add
  /// over Home or another tab, Add again, a goal's screen, a month passing)
  /// shows once Home is on screen, one a visit, and is celebrated as it
  /// shows. A journal's first check is quiet. Never in Home's way.
  Future<void> _milestones() async {
    final services = _services;
    if (services == null || !mounted) return;
    if (_checking) {
      _checkAgain = true;
      return;
    }
    _checking = true;
    try {
      do {
        _checkAgain = false;
        final shown = await services.journal.celebrateMilestones(
          show: homeIsOnScreen && services.lastMilestone.value == null,
          today: services.localDay.today,
          zone: services.localDay.zone,
        );
        if (shown != null && mounted) services.lastMilestone.value = shown;
        // A gentle challenge done (feature 41): recorded once, and the
        // pig's moment when Home is on screen and no other moment is up.
        if (homeIsOnScreen &&
            services.lastMilestone.value == null &&
            services.lastChallengeDone.value == null) {
          final done = await services.journal.finishChallenge(
            today: services.localDay.todayWire,
          );
          if (done != null && mounted) {
            services.lastChallengeDone.value = done;
          }
        }
      } while (_checkAgain && mounted);
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'home'),
      );
    } finally {
      _checking = false;
    }
  }

  /// Home came on screen, or went off it: a milestone that waits shows
  /// after this frame.
  void _onScreenChanged() {
    if (homeOnScreen.value) _milestonesAfterFrame();
  }

  void _milestonesAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_milestones());
    });
  }

  /// Today's written tip, while pig tips are on. It never holds the rest of
  /// Home up: the built-in tip shows until it comes, and stays when none
  /// does (A2's tipFor never throws).
  Future<void> _loadTip() async {
    final services = _services;
    if (services == null || !mounted) return;
    final tips = services.pigTips;
    final day = services.localDay.todayWire;
    final tip = tips != null && tips.offered && tips.on.value
        ? await tips.tipFor(day)
        : null;
    if (!mounted) return;
    final written =
        tip is WrittenTip && tip.day == day && _reportedDay != day ? tip : null;
    if (written != _written) setState(() => _written = written);
  }

  /// Report under a written tip: the day's built-in tip takes its place at
  /// once, and for the rest of the day (UX).
  Future<void> _report() async {
    final tips = _services?.pigTips;
    final tip = _written;
    if (tips == null || tip == null) return;
    await reportTip(
      context,
      tips,
      tip,
      onReported: () {
        if (!mounted) return;
        setState(() {
          _reportedDay = tip.day;
          _written = null;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final data = _data;
    return TestId.container(
      'home-screen',
      child: Scaffold(
        appBar: AppBar(title: AppBarTitle(l10n.tabHome)),
        floatingActionButton: TestId(
          'home-add',
          button: true,
          child: FloatingActionButton.extended(
            // Timeline has an Add button too, and the shell keeps both tabs
            // alive: one tag each, or a route over the shell finds two heroes.
            heroTag: 'home-add',
            onPressed: () => showEntrySheet(context),
            icon: const Icon(Icons.add),
            label: Text(l10n.homeAdd),
          ),
        ),
        body: data == null
            ? const SizedBox.shrink()
            : ListView(
                primary: true,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  // First, above the pig, while it's unanswered: lower down,
                  // with large text on a small phone, the + sat over it at
                  // rest. Once answered it's gone, and the pig is first again;
                  // "Not today" puts it away until a later day.
                  if (data.entries.isNotEmpty &&
                      !data.offerAway &&
                      context.session.accountState?.reminderOn != true) ...[
                    const _ReminderOffer(),
                    const SizedBox(height: 16),
                  ],
                  _Pig(shown: _shown(data, moment: _moment)),
                  // Right under the pig's bubble: the pig hands it over.
                  if (data.letter case final letter?) ...[
                    const SizedBox(height: 16),
                    _LetterCard(
                      letter: letter,
                      currency: data.currency,
                      customs: data.customs,
                      onThanks: () =>
                          context.services.journal.dismissLetter(letter.key),
                    ),
                  ],
                  // Right under the pig: what repeats wrote in the journal.
                  if (data.addedByRepeats.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _RepeatsCard(
                      added: data.addedByRepeats,
                      customs: data.customs,
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (data.actives.isEmpty)
                    _NoGoalCard(data: data)
                  else ...[
                    for (final (i, g) in data.actives.indexed) ...[
                      if (i > 0) const SizedBox(height: 16),
                      _GoalCard(
                        id: i == 0 ? 'goal-card' : 'goal-card-${i + 1}',
                        goal: g,
                        progress: data.progress[g.id] ?? 0,
                        currency: data.currency,
                      ),
                    ],
                    // Builds with Plus only; without it, the paywall first.
                    if (context.services.plus != null) ...[
                      const SizedBox(height: 8),
                      const _NewGoal(),
                    ],
                  ],
                  // The wait list (feature 35): one due want at a time.
                  if (data.dueWants.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _WantCard(wants: data.dueWants),
                  ],
                  const SizedBox(height: 16),
                  _WeekCard(data: data, onNothingToday: _nothingToday),
                  // The gentle challenge on (feature 41): a quiet line, no
                  // card, no nudges.
                  if (data.challenge case final on?)
                    _ChallengeLine(
                      text: l10n.chHomeLine(
                        challengeProgressText(l10n, on.kind, on.steps),
                      ),
                      onTap: () => unawaited(openChallenges(context)),
                    ),
                  if (data.unfeltYesterday.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _YesterdayCard(
                      spends: data.unfeltYesterday,
                      customs: data.customs,
                      // As the edit sheet sets it; the pig doesn't react.
                      onAnswer: (spend, feeling) => context.services.journal
                          .updateEntry(spend.copyWith(feeling: feeling)),
                      onLater: () => context.services.journal
                          .hideYesterdayFeel(context.services.localDay.todayWire),
                    ),
                  ],
                  // The year in review, in its season: right above Today's
                  // idea.
                  if (data.yearReview case final year?) ...[
                    const SizedBox(height: 16),
                    YearReviewHomeCard(
                      year: year,
                      onOpen: () => context.push(ReviewRoutes.review),
                      onNotNow: () =>
                          context.services.journal.hideYearReview(year),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _IdeaCard(
                    tip: _tip ?? tipForDay(context.services.localDay.today),
                    // The day's written tip, until "Another idea" (UX).
                    written: _tip == null ? _written : null,
                    onAnother: () => setState(() {
                      final todays = tipForDay(context.services.localDay.today);
                      // From a written tip, the day's built-in tip comes
                      // first; the written one is back tomorrow.
                      _tip = _tip == null && _written != null
                          ? todays
                          : nextTip(_tip ?? todays);
                    }),
                    onReport: _report,
                  ),
                ],
              ),
      ),
    );
  }
}

/// The pig as Home [shown] it: its face (plan §4.2, feature 7) and its
/// line, the reaction to what was just added, if any (§4.4).
class _Pig extends StatelessWidget {
  const _Pig({required this.shown});

  final PigShown shown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final name = context.session.pigName;
    return Column(
      children: [
        // Its own node, read before the line, named by the face it shows:
        // "Your pig looks calm." (R2).
        Semantics(
          container: true,
          identifier: 'home-pig',
          label: pigA11yLabel(l10n, shown.face),
          child: PigView(mood: shown.face),
        ),
        // Its name, if it has one (feature 1): small and muted, above the
        // speech box.
        if (name != null) ...[
          const SizedBox(height: 4),
          TestId.container(
            'home-pig-name',
            child: Text(
              name,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: context.palette.mutedText),
            ),
          ),
        ],
        const SizedBox(height: 8),
        TestId.container(
          'home-pig-line',
          child: Semantics(
            liveRegion: true,
            child: PigBubble(
              text: pigLineText(l10n, shown.lineKey, shown.args),
            ),
          ),
        ),
      ],
    );
  }
}

/// What repeats added while the app was away, until OK: up to 3 (name,
/// amount, day), and "and N more", which opens Timeline. The journal says
/// so once, since it wrote there without the person.
class _RepeatsCard extends StatelessWidget {
  const _RepeatsCard({required this.added, required this.customs});

  /// Newest first.
  final List<Entry> added;

  /// Your own categories by id: an entry's name can be one's.
  final Map<String, CustomCategory> customs;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = context.session;
    final locale = session.device.localeName;
    final today = context.services.localDay.today;
    final shown = added.take(3).toList();
    final more = added.length - shown.length;
    return TestId.container(
      'home-repeats',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.repeatAddedTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final e in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TestId.container(
                    'home-repeats-${e.id}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          repeatEntryName(l10n, e, customs),
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        // The cards' body style (decision 57).
                        Text(
                          [
                            formatMoney(e.amountMinor, e.currency, locale),
                            dayLabel(
                              l10n,
                              session.dateLocale,
                              e.date,
                              today: today,
                            ),
                          ].join(' · '),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                children: [
                  if (more > 0)
                    TestId(
                      'home-repeats-more',
                      button: true,
                      child: TextButton(
                        onPressed: () => context.go(AppTab.timeline.path),
                        child: ButtonLabel(l10n.repeatAddedMore(more)),
                      ),
                    ),
                  TestId(
                    'home-repeats-ok',
                    button: true,
                    child: TextButton(
                      // All of them, "and N more" too.
                      onPressed: () =>
                          context.services.journal.markRepeatsSeen(added),
                      child: ButtonLabel(l10n.repeatAddedOk),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Once, after the first entry, until answered (plan §3.2); "Not today" puts
/// it away until a later day, and the third one answers it.
class _ReminderOffer extends StatelessWidget {
  const _ReminderOffer();

  static const time = ReminderTime(20, 0);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // The time on one line: "PM" never breaks off from "8:00".
    final at = timeOnOneLine(
      MaterialLocalizations.of(context)
          .formatTimeOfDay(const TimeOfDay(hour: 20, minute: 0)),
    );
    Future<void> answer({required bool yes}) async {
      final services = context.services;
      final session = context.readSession;
      if (yes) {
        await session.updateReminder(on: true, time: time);
        await services.notifications.request();
      }
      await services.journal.answerReminderOffer();
    }

    // "Not today": away until a later day, the reminder left off; the
    // third one answers it, as "No thanks" does.
    Future<void> later() => context.services.journal
        .putReminderOfferAway(context.services.localDay.todayWire);

    return Card(
      child: Padding(
        // The close icon's 48 dp target sits over the top and end padding,
        // so the title starts where it did and the rest keeps its 16.
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // At large text the title wraps beside the icon, which
                // stays at the top.
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    // Words whole beside the icon: as much smaller as the
                    // longest one needs, never below normal size.
                    child: WholeWordsText(
                      l10n.reminderOfferTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
                TestId(
                  'home-reminder-later',
                  button: true,
                  child: IconButton(
                    tooltip: l10n.reminderOfferNotToday,
                    icon: const Icon(Icons.close),
                    onPressed: later,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.reminderOfferBody,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  // One line when both fit; else full width, the yes on top.
                  ButtonPair(
                    secondary: TestId(
                      'home-reminder-no',
                      button: true,
                      child: TextButton(
                        onPressed: () => answer(yes: false),
                        child: ButtonLabel(l10n.reminderOfferNo),
                      ),
                    ),
                    primary: TestId(
                      'home-reminder-yes',
                      button: true,
                      child: FilledButton(
                        onPressed: () => answer(yes: true),
                        child: ButtonLabel(l10n.reminderOfferYes(at)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// With no active goal: a way to start one (and the last goal's name if it
/// was reached).
class _NoGoalCard extends StatelessWidget {
  const _NoGoalCard({required this.data});

  final _HomeData data;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final last = data.goals.firstOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.goalCardEmptyTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              l10n.goalCardEmptyBody,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TestId(
              'goal-create',
              button: true,
              // A plain filled button: its approved look (the accent fill).
              child: FilledButton(
                onPressed: () => context.push(GoalRoutes.create),
                child: ButtonLabel(l10n.goalCardEmptyButton),
              ),
            ),
            // Under the button (decision 57).
            if (last != null && last.status == GoalStatus.reached) ...[
              const SizedBox(height: 8),
              // Opens the reached goal's read-only detail (R1).
              TestId(
                'goal-card-reached',
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => context.push(GoalRoutes.detail(last.id)),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.goalCardReached(last.name),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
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

/// Home's line while a gentle challenge is on (feature 41): a line, not a
/// card. Its text starts where the cards' text does (a card's 4 dp margin
/// and 16 dp padding), a chevron at its end says a tap opens the page, the
/// row is at least 48 dp tall, and TalkBack and VoiceOver hear "Opens the
/// challenge" after it.
class _ChallengeLine extends StatelessWidget {
  const _ChallengeLine({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: TestId(
        'home-challenge',
        button: true,
        child: Semantics(
          hint: AppLocalizations.of(context).chHomeLineHint,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: WholeWordsText(
                        text,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: muted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Home's New goal, under the last goal card, in builds with Plus: a goal
/// beside the ones there needs Plus (decision 79), so without it the
/// paywall opens first. Quiet, so Add stays Home's main action: "+ New
/// goal" as a text button in the accent, sized to its words, at the cards'
/// start, so it never sits under or next to the floating Add button at the
/// screen's end, at any scroll position.
class _NewGoal extends StatelessWidget {
  const _NewGoal();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TestId(
        'home-new-goal',
        button: true,
        child: TextButton.icon(
          onPressed: () async {
            if (!await requirePlus(context)) return;
            if (context.mounted) unawaited(context.push(GoalRoutes.create));
          },
          icon: const Icon(Icons.add),
          label: ButtonLabel(l10n.homeNewGoal),
        ),
      ),
    );
  }
}

/// One active goal's rainbow and numbers; a tap opens it. With Plus there
/// can be several, oldest first (decision 79).
class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.id,
    required this.goal,
    required this.progress,
    required this.currency,
  });

  /// The card's test id: goal-card for the first, then goal-card-2 and on.
  final String id;
  final Goal goal;
  final int progress;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = context.session.device.localeName;
    final percent = goalPercent(
      progressMinor: progress,
      targetMinor: goal.targetMinor,
    );
    final saved = formatMoney(progress, currency, locale);
    final target = formatMoney(goal.targetMinor, currency, locale);
    return TestId(
      id,
      button: true,
      // Card's own 4 dp margin, outside the ring, so the ring sits on the
      // card's edge (F3).
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: FocusRing(
        radius: 12,
        insets: EdgeInsets.zero,
        builder: (_, focus) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          focusNode: focus,
          onTap: () => context.push(GoalRoutes.detail(goal.id)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Builder(
              builder: (context) {
                final numbers = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(goal.name, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    WholeWordsText(
                      l10n.goalCardProgress(saved, target),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      l10n.goalCardPercent(formatPercent(percent, locale)),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                );
                // At large text the rainbow goes above the numbers, so the
                // amounts get the card's whole width.
                if (MediaQuery.textScalerOf(context).scale(1) >= 1.3) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: SizedBox(
                          width: 160,
                          child: Rainbow(percent: percent),
                        ),
                      ),
                      const SizedBox(height: 12),
                      numbers,
                    ],
                  );
                }
                return Row(
                  children: [
                    SizedBox(width: 96, child: Rainbow(percent: percent)),
                    const SizedBox(width: 16),
                    Expanded(child: numbers),
                  ],
                );
              },
            ),
          ),
        ),
      ),
      ),
      ),
    );
  }
}

/// This week (Monday to today): spent, saved, the plan bar, the spends that
/// felt worth it, from 2 days on, how many days were noted (feature 6), and
/// from 18:00 on a day with nothing noted yet, "Nothing today" (feature 27).
/// The wants due on [today] or before, the one due longest first; among
/// those due the same day, the list's order (the oldest first).
List<Want> dueFirst(List<Want> wants, String today) {
  final due = [
    for (final (i, w) in wants.indexed)
      if (w.dueBy(today)) (i, w),
  ]..sort((a, b) {
      final day = a.$2.dueOn.compareTo(b.$2.dueOn);
      return day != 0 ? day : a.$1.compareTo(b.$1);
    });
  return [for (final (_, w) in due) w];
}

/// The wait list's question about the want due longest (feature 35), and a
/// link to the list when more are due.
class _WantCard extends StatelessWidget {
  const _WantCard({required this.wants});

  final List<Want> wants;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final want = wants.first;
    final more = wants.length - 1;
    return TestId.container(
      'home-want',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WantQuestion(
                // A new want after an answer starts fresh.
                key: ValueKey(want.id),
                want: want,
                today: context.services.localDay.todayWire,
                onLetGo: () => unawaited(letWantGo(context, want)),
                onYes: () => unawaited(addWantNow(context, want)),
                onLater: () => unawaited(askWantTomorrow(context, want)),
                leading: more > 0
                    ? TestId(
                        'home-want-more',
                        button: true,
                        child: TextButton(
                          onPressed: () => context.push(MeRoutes.wants),
                          child: ButtonLabel(l10n.waitMore(more)),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.data, required this.onNothingToday});

  final _HomeData data;

  /// Notes today with no money (feature 27).
  final VoidCallback onNothingToday;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = context.session.device.localeName;
    final services = context.services;
    final today = services.localDay.todayWire;
    final period = periodContaining(PeriodKind.week, today);
    final week = summarize(
      period: period,
      today: today,
      entries: [for (final e in data.entries) SummaryEntry.of(e)],
      planMinor: data.plan,
      locale: context.session.dateLocale,
      categoryLabel: (id) => categoryName(l10n, id, data.customs),
    );
    String money(int minor) => formatMoney(minor, data.currency, locale);
    final ink = theme.textTheme.bodyLarge?.copyWith(
      color: theme.colorScheme.onSurface,
    );
    final percent = week.planPercent;
    // The days the person noted something: a repeat's entries don't count,
    // a day noted "Nothing today" does.
    final noted = ownNotedDays(
      data.entries,
      period,
      nothingDays: data.nothingDays,
    );
    final offerNothing = offersNothingToday(
      localHour: services.clock.nowIn(services.localDay.zone).hour,
      today: today,
      entries: data.entries,
      nothingDays: data.nothingDays,
    );
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return TestId.container(
      'home-week',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.weekTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  Text(l10n.weekSpent(money(week.spentMinor)), style: ink),
                  Text(l10n.weekSaved(money(week.savedMinor)), style: ink),
                ],
              ),
              if (percent != null && data.plan != null) ...[
                const SizedBox(height: 12),
                Text(l10n.weekPlan(money(data.plan!)), style: muted),
                const SizedBox(height: 6),
                PlanBar(percent: percent),
              ],
              if (week.worth > 0) ...[
                const SizedBox(height: 12),
                Text(l10n.weekWorth(week.worth), style: muted),
              ],
              if (noted >= notedDaysMin) ...[
                const SizedBox(height: 12),
                TestId(
                  'home-week-noted',
                  child: Text(l10n.weekNotedDays(noted), style: muted),
                ),
              ],
              if (offerNothing) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TestId(
                    'home-week-nothing',
                    button: true,
                    child: TextButton(
                      onPressed: onNothingToday,
                      child: ButtonLabel(l10n.nothingTodayButton),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// How did yesterday feel? Up to three of yesterday's spends with no feeling
/// yet, each with the three feelings. An answer is that spend's feeling, as
/// the edit sheet sets it, and its row goes; the card goes with the last one.
/// "Not now" hides it until tomorrow. It never counts the rest, and never
/// mentions how anything felt.
class _YesterdayCard extends StatelessWidget {
  const _YesterdayCard({
    required this.spends,
    required this.customs,
    required this.onAnswer,
    required this.onLater,
  });

  final List<Entry> spends;

  /// Your own categories by id: a spend in one is named as you typed it.
  final Map<String, CustomCategory> customs;
  final void Function(Entry spend, Feeling feeling) onAnswer;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = context.session.device.localeName;
    return TestId.container(
      'home-yesterday',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.yesterdayFeelTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              // The cards' body style (decision 57).
              Text(
                l10n.yesterdayFeelBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              for (final spend in spends) ...[
                const SizedBox(height: 16),
                TestId.container(
                  'home-yesterday-${spend.id}',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LayoutBuilder(
                        builder: (context, box) {
                          final title = Text(
                            spend.note.isNotEmpty
                                ? spend.note
                                : categoryName(l10n, spend.categoryId ?? '', customs),
                            style: theme.textTheme.bodyLarge,
                          );
                          // Spends in ink: never red, never a minus sign. One
                          // line; a very large amount gets smaller rather than
                          // pushing the title out.
                          final amount = FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text(
                              formatMoney(spend.amountMinor, spend.currency, locale),
                              maxLines: 1,
                              softWrap: false,
                              style: theme.textTheme.bodyLarge,
                            ),
                          );
                          // At large text the amount gets its own line under
                          // the title, as on Timeline, so the title keeps
                          // whole words.
                          if (MediaQuery.textScalerOf(context).scale(1) >= 1.3) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                title,
                                Align(alignment: AlignmentDirectional.centerEnd, child: amount),
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: title),
                              const SizedBox(width: 8),
                              // At most half the row.
                              ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                                child: amount,
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      ChipWrap(
                        chips: (rowWidth) => [
                          for (final (feeling, label) in [
                            (Feeling.worthIt, l10n.feelWorth),
                            (Feeling.notSure, l10n.feelNotSure),
                            (Feeling.notReally, l10n.feelNotReally),
                          ])
                            TestId(
                              'home-yesterday-${spend.id}-${feeling.id}',
                              button: true,
                              child: ChoiceChip(
                                label: ChipLabel(label, rowWidth: rowWidth),
                                selected: false,
                                onSelected: (_) => onAnswer(spend, feeling),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TestId(
                  'home-yesterday-later',
                  button: true,
                  child: TextButton(
                    onPressed: onLater,
                    child: ButtonLabel(l10n.yesterdayFeelLater),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The pig's letter about last month, in a month's first days: the facts that
/// apply as bullets, warmest first, the days always last; "Thanks!" puts it
/// away for that month.
class _LetterCard extends StatelessWidget {
  const _LetterCard({
    required this.letter,
    required this.currency,
    required this.customs,
    required this.onThanks,
  });

  final MonthlyLetter letter;
  final String currency;

  /// Your own categories by id: the "worth it" one may be one of them.
  final Map<String, CustomCategory> customs;
  final VoidCallback onThanks;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = context.session;
    // The money as the phone writes it; the month in the app's language
    // (Me → Language may differ from the phone's, feature 33).
    final locale = session.device.localeName;
    final month = DateFormat.MMMM(
      intlDateLocale(session.dateLocale),
    ).format(letter.month);
    final body = theme.textTheme.bodyMedium;
    final muted = body?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final goals = letter.goalsReached;
    final facts = <(String, String)>[
      if (goals.length == 1)
        ('home-letter-goals', l10n.letterGoal(goals.single))
      else if (goals.length > 1)
        ('home-letter-goals', l10n.letterGoals(goals.length)),
      if (letter.savedMinor > 0)
        ('home-letter-saved', l10n.letterSaved(formatMoney(letter.savedMinor, currency, locale))),
      if (letter.worthCategoryId case final id?)
        ('home-letter-worth', l10n.letterWorth(categoryName(l10n, id, customs))),
      if (letter.letGoMinor > 0)
        (
          'home-letter-let-go',
          l10n.letterLetGo(formatMoney(letter.letGoMinor, currency, locale)),
        ),
      ('home-letter-days', l10n.letterDays(letter.days)),
    ];
    return TestId.container(
      'home-letter',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.letterTitle(month), style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              // The cards' body style (decision 57).
              Text(l10n.letterHello(month), style: muted),
              const SizedBox(height: 4),
              for (final (id, fact) in facts)
                TestId.container(
                  id,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(child: Text('•', style: body)),
                        const SizedBox(width: 8),
                        Expanded(child: Text(fact, style: body)),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(l10n.letterBye, style: muted),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TestId(
                  'home-letter-thanks',
                  button: true,
                  child: TextButton(
                    onPressed: onThanks,
                    child: ButtonLabel(l10n.letterThanks),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Today's idea (plan §4.5): one a day; "Another idea" steps to the next.
/// With pig tips on, the day's [written] tip comes first, with "Written by
/// AI" and Report under it; the built-in tips have neither (UX).
class _IdeaCard extends StatelessWidget {
  const _IdeaCard({
    required this.tip,
    this.written,
    required this.onAnother,
    required this.onReport,
  });

  final int tip;
  final WrittenTip? written;
  final VoidCallback onAnother;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final written = this.written;
    final another = TestId(
      'home-idea-another',
      button: true,
      child: TextButton(
        onPressed: onAnother,
        child: ButtonLabel(l10n.ideaAnother),
      ),
    );
    return TestId.container(
      'home-idea',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.ideaTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              // The cards' body style (decision 57).
              Text(
                written?.text ?? tipText(l10n, tip),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              // A label, not a sentence (UX): caption size, muted.
              if (written != null) ...[
                const SizedBox(height: 8),
                TestId(
                  'home-idea-ai',
                  child: Text(
                    l10n.ideaWrittenByAi,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                // A built-in tip: "Another idea" alone, as ever.
                child: written == null
                    ? another
                    : Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        children: [
                          TestId(
                            'home-idea-report',
                            button: true,
                            child: TextButton(
                              onPressed: onReport,
                              child: ButtonLabel(l10n.ideaReport),
                            ),
                          ),
                          another,
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
