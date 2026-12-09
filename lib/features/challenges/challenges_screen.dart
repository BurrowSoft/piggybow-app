import 'dart:async';

import 'package:flutter/material.dart';

import '../../challenges/challenges.dart';
import '../../core/app_dates.dart';
import '../../core/button_label.dart';
import '../../core/clock.dart';
import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../core/tonal_button.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../session/session_scope.dart';

/// Me → Your pig → Gentle challenges (feature 41): the four, each with what
/// counts; one at a time; its progress in words while it's on, and "Stop
/// this challenge" (one tap, silent); the ones done, with their month.

/// A challenge's name.
String challengeName(AppLocalizations l10n, ChallengeKind kind) =>
    switch (kind) {
      ChallengeKind.noSpendWeekend => l10n.chNoSpendWeekend,
      ChallengeKind.saveWeekly => l10n.chSaveWeekly,
      ChallengeKind.noteSevenDays => l10n.chNoteWeek,
      ChallengeKind.waitWants => l10n.chWaitWants,
    };

/// What counts for it.
String challengeHow(AppLocalizations l10n, ChallengeKind kind) =>
    switch (kind) {
      ChallengeKind.noSpendWeekend => l10n.chNoSpendWeekendHow,
      ChallengeKind.saveWeekly => l10n.chSaveWeeklyHow,
      ChallengeKind.noteSevenDays => l10n.chNoteWeekHow,
      ChallengeKind.waitWants => l10n.chWaitWantsHow,
    };

/// Its progress in words: "2 of 7 days", "1 of 3 wants waited for".
String challengeProgressText(
  AppLocalizations l10n,
  ChallengeKind kind,
  int steps,
) => switch (kind) {
  ChallengeKind.noSpendWeekend ||
  ChallengeKind.noteSevenDays => l10n.chProgressDays(steps, kind.target),
  ChallengeKind.saveWeekly => l10n.chProgressWeeks(steps),
  ChallengeKind.waitWants => l10n.chProgressWants(steps),
};

/// The challenges' page, full screen over the tabs (from Me's row and
/// Home's line).
Future<void> openChallenges(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const ChallengesScreen()),
    );

class ChallengesScreen extends StatefulWidget {
  const ChallengesScreen({super.key});

  @override
  State<ChallengesScreen> createState() => _ChallengesScreenState();
}

class _ChallengesScreenState extends State<ChallengesScreen> {
  ({ActiveChallenge challenge, int steps})? _on;
  List<DoneChallenge>? _done;
  AppServices? _services;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final services = _services = context.services;
      services.journal.addListener(_load);
      _load();
    });
  }

  @override
  void dispose() {
    _services?.journal.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final store = _services?.journal;
    if (store == null) return;
    final on = await store.challengeProgress();
    final done = await store.challengesDone();
    if (!mounted) return;
    setState(() {
      _on = on;
      _done = done;
    });
  }

  Future<void> _start(ChallengeKind kind) => context.services.journal
      .startChallenge(kind, today: context.services.localDay.todayWire);

  /// One tap, silent: no dialog, no message, nothing recorded.
  Future<void> _stop() => context.services.journal.stopChallenge();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final done = _done;
    final on = _on;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return TestId.container(
      'challenges-screen',
      child: Scaffold(
        appBar: AppBar(title: AppBarTitle(l10n.chMeRow)),
        body: done == null
            ? const SizedBox.shrink()
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  for (final kind in ChallengeKind.values) ...[
                    TestId.container(
                      'challenge-${kind.id}',
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: WholeWordsText(
                                  challengeName(l10n, kind),
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                              const SizedBox(height: 4),
                              WholeWordsText(
                                challengeHow(l10n, kind),
                                style: muted,
                              ),
                              const SizedBox(height: 8),
                              if (on?.challenge.kind == kind) ...[
                                TestId.container(
                                  'challenge-progress',
                                  child: WholeWordsText(
                                    challengeProgressText(
                                      l10n,
                                      kind,
                                      on!.steps,
                                    ),
                                    style: theme.textTheme.bodyLarge,
                                  ),
                                ),
                                TestId(
                                  'challenge-stop',
                                  button: true,
                                  child: TextButton(
                                    onPressed: () => unawaited(_stop()),
                                    child: ButtonLabel(l10n.chStop),
                                  ),
                                ),
                              ] else if (on == null)
                                TestId(
                                  'challenge-start-${kind.id}',
                                  button: true,
                                  child: TonalButton(
                                    onPressed: () => unawaited(_start(kind)),
                                    child: ButtonLabel(l10n.chStart),
                                  ),
                                )
                              else
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: TestId.container(
                                    'challenge-busy-${kind.id}',
                                    child: WholeWordsText(
                                      l10n.chOneAtATime,
                                      style: muted,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (done.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Semantics(
                      header: true,
                      child: Text(
                        l10n.chDoneHeader,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    for (final (i, d) in done.reversed.indexed)
                      TestId.container(
                        'challenge-done-$i',
                        child: FocusRing(builder: (_, focus) => ListTile(
                          focusNode: focus,
                          contentPadding: EdgeInsets.zero,
                          title: WholeWordsText(challengeName(l10n, d.kind)),
                          subtitle: WholeWordsText(
                            AppDates.monthYear(
                              context.session.dateLocale,
                              parseWireDate(d.doneOn)!,
                            ),
                          ),
                        )),
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}
