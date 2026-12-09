import 'package:flutter/material.dart';

import '../../core/app_dates.dart';
import '../../core/button_label.dart';
import '../../core/button_pair.dart';
import '../../core/fit_text.dart';
import '../../core/semantics_id.dart';
import '../../core/tonal_button.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../pig/pig_mood.dart';
import '../../session/session_scope.dart';
import '../pig/pig_view.dart';

/// Home's year in review card (feature 45), above Today's idea, from
/// 1 December to 15 January once the year holds its entries: the delighted
/// pig, "Your 2026 with Mochi", the way in, and "Not now", which puts it
/// away for that year (its row in Me stays).
class YearReviewHomeCard extends StatelessWidget {
  const YearReviewHomeCard({
    super.key,
    required this.year,
    required this.onOpen,
    required this.onNotNow,
  });

  /// The year reviewed.
  final int year;
  final VoidCallback onOpen;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = context.session;
    final title = WholeWordsText(
      l10n.yirHomeTitle(
        AppDates.year(session.dateLocale, year),
        session.pigName ?? l10n.yirYourPig,
      ),
      style: theme.textTheme.titleMedium,
    );
    const pig = PigView(mood: PigMood.delighted, size: 72);
    return TestId.container(
      'home-year-review',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // At large text the pig goes above the title, so the title
              // gets the card's whole width.
              if (MediaQuery.textScalerOf(context).scale(1) >= 1.3) ...[
                const Center(child: pig),
                const SizedBox(height: 12),
                title,
              ] else
                Row(
                  children: [
                    pig,
                    const SizedBox(width: 16),
                    Expanded(child: title),
                  ],
                ),
              const SizedBox(height: 12),
              // One line when both fit; else full width, the way in on top,
              // as Home's other offers do.
              ButtonPair(
                secondary: TestId(
                  'home-year-review-not-now',
                  button: true,
                  child: TextButton(
                    onPressed: onNotNow,
                    child: ButtonLabel(l10n.yirHomeNotNow),
                  ),
                ),
                primary: TestId(
                  'home-year-review-open',
                  button: true,
                  child: TonalButton(
                    onPressed: onOpen,
                    child: ButtonLabel(l10n.yirHomeLine),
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
