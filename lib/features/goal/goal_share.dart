import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import '../../core/app_dates.dart';
import '../../core/button_label.dart';
import '../../core/clock.dart';
import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../core/share_card.dart';
import '../../journal/goal.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/money.dart';
import '../../pig/pig_mood.dart';
import '../../session/session_scope.dart';
import '../pig/pig_view.dart';
import 'rainbow.dart';

/// Sharing a reached goal (feature 38): a card made on the phone, like the
/// year in review's, and the preview it's shared from.

/// The goal card's file: never the goal's name.
const goalCardFileName = 'piggybow-goal.png';

/// The card's lines under the goal's name: the month it was reached (month
/// and year only) with the pig; and, only with [showAmounts], what's saved
/// toward it now. Nothing else: no day, no other date, no category, note
/// or other goal.
List<String> goalShareLines(
  AppLocalizations l10n, {
  required DateTime reachedMonth,
  required String dateLocale,
  required String? pigName,
  required int savedMinor,
  required String currency,
  required String locale,
  required bool showAmounts,
}) => [
  l10n.goalShareReached(
    AppDates.monthYear(dateLocale, reachedMonth),
    pigName ?? l10n.yirYourPig,
  ),
  if (showAmounts)
    l10n.goalShareSaved(formatMoney(savedMinor, currency, locale)),
];

/// The preview, full screen over the tabs, for the reached goal [goalId].
Future<void> openGoalShare(BuildContext context, String goalId) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => GoalShareScreen(goalId: goalId)),
    );

/// A card that leaves the phone only when the person shares it: the
/// delighted pig, the full rainbow, the goal's name and [goalShareLines].
/// Its own repaint boundary, so the picture is exactly what the preview
/// shows, on the page's colour.
class GoalShareCard extends StatelessWidget {
  const GoalShareCard({
    super.key,
    required this.goal,
    required this.reachedMonth,
    required this.savedMinor,
    required this.currency,
    required this.showAmounts,
  });

  final Goal goal;

  /// The month it was reached, on the phone's calendar.
  final DateTime reachedMonth;
  final int savedMinor;
  final String currency;
  final bool showAmounts;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = context.session;
    final ink = theme.colorScheme.onSurface;
    final lines = goalShareLines(
      l10n,
      reachedMonth: reachedMonth,
      dateLocale: session.dateLocale,
      pigName: session.pigName,
      savedMinor: savedMinor,
      currency: currency,
      locale: session.device.localeName,
      showAmounts: showAmounts,
    );
    return RepaintBoundary(
      child: ColoredBox(
        color: theme.colorScheme.surface,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: PigView(mood: PigMood.delighted, size: 120),
                  ),
                  const SizedBox(height: 12),
                  // Drawn only: the name says what was reached.
                  const ExcludeSemantics(child: Rainbow(percent: 100)),
                  const SizedBox(height: 16),
                  WholeWordsText(
                    goal.name,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(color: ink),
                  ),
                  for (final line in lines) ...[
                    const SizedBox(height: 12),
                    WholeWordsText(
                      line,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(color: ink),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The share preview: the card as it will be shared, "Show amounts" (off at
/// first), and "Share", which hands the picture to the share sheet. The ×
/// goes back. Only a reached goal has one; anything else shows nothing.
class GoalShareScreen extends StatefulWidget {
  const GoalShareScreen({super.key, required this.goalId});

  final String goalId;

  @override
  State<GoalShareScreen> createState() => _GoalShareScreenState();
}

class _GoalShareScreenState extends State<GoalShareScreen> {
  final _card = GlobalKey();
  Goal? _goal;
  DateTime? _month;
  int _saved = 0;
  String _currency = 'USD';
  var _amounts = false;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final services = context.services;
      final store = services.journal;
      final goal = await store.goal(widget.goalId);
      final reachedAt = goal?.reachedAt;
      if (goal == null ||
          goal.status != GoalStatus.reached ||
          reachedAt == null) {
        return;
      }
      final saved = await store.goalProgress(goal);
      final currency = await store.currency() ?? 'USD';
      final day = Clock.localDateOf(reachedAt, services.localDay.zone);
      if (!mounted) return;
      setState(() {
        _goal = goal;
        _month = DateTime(day.year, day.month);
        _saved = saved;
        _currency = currency;
      });
    });
  }

  Future<void> _share() async {
    final card = _card.currentContext?.findRenderObject();
    if (_busy || card is! RenderRepaintBoundary) return;
    setState(() => _busy = true);
    try {
      await shareCard(card, fileName: goalCardFileName);
    } on Object catch (error, stack) {
      // Nothing went anywhere, and the preview stays as it was; a debug
      // build or a test says why (never a release build).
      assert(() {
        debugPrint('Goal card: the share failed: $error\n$stack');
        return true;
      }());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final goal = _goal;
    final month = _month;
    return TestId.container(
      'goal-share-screen',
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TestId(
                  'goal-share-close',
                  button: true,
                  child: IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: l10n.yirClose,
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
              if (goal != null && month != null)
                // Not a lazy list: the card stays built, however far the
                // page is scrolled, for its picture.
                Expanded(
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TestId.container(
                          'goal-share-card',
                          child: GoalShareCard(
                            key: _card,
                            goal: goal,
                            reachedMonth: month,
                            savedMinor: _saved,
                            currency: _currency,
                            showAmounts: _amounts,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TestId(
                          'goal-share-amounts',
                          child: FocusRing(builder: (_, focus) => SwitchListTile(
                            focusNode: focus,
                            title: Text(l10n.yirShowAmounts),
                            value: _amounts,
                            onChanged: (on) => setState(() => _amounts = on),
                          )),
                        ),
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: TestId(
                            'goal-share-send',
                            button: true,
                            child: FilledButton(
                              onPressed: _busy ? null : _share,
                              child: ButtonLabel(l10n.goalShareSend),
                            ),
                          ),
                        ),
                      ],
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
