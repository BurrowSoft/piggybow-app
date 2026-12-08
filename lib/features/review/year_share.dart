import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import '../../core/app_dates.dart';
import '../../core/button_label.dart';
import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/semantics_id.dart';
import '../../core/share_card.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/money.dart';
import '../../pig/pig_mood.dart';
import '../../session/session_scope.dart';
import '../../summary/year_review.dart';
import '../pig/pig_view.dart';

/// The share card's facts, in order: the things noted, the goals reached
/// (how many, never their names) and, only with [showAmounts], what was put
/// aside. Never a category's name.
List<String> yearShareFacts(
  AppLocalizations l10n,
  YearReview review, {
  required String currency,
  required String locale,
  required bool showAmounts,
}) => [
  l10n.yirNotedTitle(review.entries),
  if (review.goalsReached.isNotEmpty)
    l10n.yirGoalsTitle(review.goalsReached.length),
  if (showAmounts && review.savedMinor > 0)
    l10n.yirSavedTitle(formatMoney(review.savedMinor, currency, locale)),
];

/// piggybow-2026.png: the year reviewed, as stored (never another era).
String yearCardFileName(int year) =>
    'piggybow-${year.toString().padLeft(4, '0')}.png';

/// The year card's share goes through the share cards' own (feature 38
/// shares a reached goal's the same way).
typedef YearShareHooks = ShareCardHooks;

/// [card] as a PNG ([renderShareCard]).
Future<List<int>> renderYearCard(RenderRepaintBoundary card) =>
    renderShareCard(card);

/// The year card through the share sheet ([shareCard]): piggybow-YYYY.png,
/// the PNG alone, deleted once the sheet returns.
Future<void> shareYearCard(
  RenderRepaintBoundary card, {
  required int year,
  ShareCardHooks? hooks,
}) => shareCard(card, fileName: yearCardFileName(year), hooks: hooks);

/// A card that leaves the phone only when the person shares it:
/// the delighted pig, "2026 with Mochi" and [yearShareFacts]. Its own
/// repaint boundary, so the picture is exactly what the preview shows, on
/// the page's colour (no see-through corners).
class YearShareCard extends StatelessWidget {
  const YearShareCard({
    super.key,
    required this.review,
    required this.currency,
    required this.showAmounts,
  });

  final YearReview review;
  final String currency;
  final bool showAmounts;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = context.session;
    final ink = theme.colorScheme.onSurface;
    final facts = yearShareFacts(
      l10n,
      review,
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
                  // The pig's outfit (feature 46) takes its place here once
                  // it ships.
                  const Center(
                    child: PigView(mood: PigMood.delighted, size: 120),
                  ),
                  const SizedBox(height: 16),
                  WholeWordsText(
                    l10n.yirShareTitle(
                      AppDates.year(session.dateLocale, review.year),
                      review.pigName ?? l10n.yirYourPig,
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(color: ink),
                  ),
                  for (final fact in facts) ...[
                    const SizedBox(height: 12),
                    WholeWordsText(
                      fact,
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

/// The share preview, from the last card's "Share my year": the card as it
/// will be shared, "Show amounts" (off at first, and only when something
/// was put aside), and "Share my year", which hands the picture to the
/// share sheet. The × goes back to the last card.
class YearShareScreen extends StatefulWidget {
  const YearShareScreen({
    super.key,
    required this.review,
    required this.currency,
  });

  final YearReview review;
  final String currency;

  @override
  State<YearShareScreen> createState() => _YearShareScreenState();
}

class _YearShareScreenState extends State<YearShareScreen> {
  final _card = GlobalKey();
  var _amounts = false;
  var _busy = false;

  Future<void> _share() async {
    final card = _card.currentContext?.findRenderObject();
    if (_busy || card is! RenderRepaintBoundary) return;
    setState(() => _busy = true);
    try {
      await shareYearCard(card, year: widget.review.year);
    } on Object catch (error, stack) {
      // Nothing went anywhere, and the preview stays as it was; a debug
      // build or a test says why (never a release build).
      assert(() {
        debugPrint('Year card: the share failed: $error\n$stack');
        return true;
      }());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return TestId.container(
      'yir-share-screen',
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TestId(
                  'yir-share-close',
                  button: true,
                  child: IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: l10n.yirClose,
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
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
                        'yir-share-card',
                        child: YearShareCard(
                          key: _card,
                          review: widget.review,
                          currency: widget.currency,
                          showAmounts: _amounts,
                        ),
                      ),
                      if (widget.review.savedMinor > 0) ...[
                        const SizedBox(height: 8),
                        TestId(
                          'yir-share-amounts',
                          child: FocusRing(builder: (_, focus) => SwitchListTile(
                            focusNode: focus,
                            title: Text(l10n.yirShowAmounts),
                            value: _amounts,
                            onChanged: (on) => setState(() => _amounts = on),
                          )),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: TestId(
                          'yir-share-send',
                          button: true,
                          child: FilledButton(
                            onPressed: _busy ? null : _share,
                            child: ButtonLabel(l10n.yirShare),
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
