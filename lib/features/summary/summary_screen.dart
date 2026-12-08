import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/fit_text.dart';
import '../../core/plan_bar.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../journal/category.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/locale.dart';
import '../../money/money.dart';
import '../../router.dart';
import '../../session/session_scope.dart';
import '../../summary/category_plans.dart';
import '../../summary/compare.dart';
import '../../summary/summary.dart';
import '../shell/segmented.dart';
import '../shell/tab_top.dart';
import 'patterns_view.dart';

/// The Summary tab (plan §3.7, decisions 29 and 52): a week or a month at a
/// time, back as far as the oldest entry's period. Spent and saved, the plan
/// bar (the current week only), spending by category, and how the spends
/// felt. In a week, each category says gently how it compares with the week
/// before (feature 13), in words only: no number, arrow or colour, so it
/// never turns into a score.
class SummaryScreen extends StatefulWidget {
  const SummaryScreen({super.key});

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

/// What Summary reads from the journal, in one go.
class _SummaryData {
  const _SummaryData({
    required this.entries,
    required this.currency,
    required this.planMinor,
    required this.customs,
    this.letGo = const [],
    this.plans = const {},
    this.planOrder = const [],
  });

  /// The category plans (feature 37), by category id, and the categories
  /// shown, in the Add sheet's order: the built-ins not hidden, then your
  /// own not hidden (their plans still show after Plus ended, as their
  /// spends do).
  final Map<String, int> plans;
  final List<String> planOrder;

  final List<SummaryEntry> entries;

  /// The wait list's let-go amounts (feature 35), by day, in the journal's
  /// currency.
  final List<({String day, int homeMinor})> letGo;
  final String currency;
  final int? planMinor;

  /// Your own categories by id (Plus): their spends show under their names.
  final Map<String, CustomCategory> customs;
}

class _SummaryScreenState extends State<SummaryScreen>
    with ScrollsToTopOnTabTap {
  _SummaryData? _data;
  AppServices? _services;
  PeriodKind _kind = PeriodKind.week;

  /// The period shown; null is the current one (it moves on with the day).
  Period? _shown;

  @override
  AppTab get tab => AppTab.summary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final services = _services = context.services;
      services.journal.addListener(_load);
      services.localDay.addListener(_load);
      _load();
    });
  }

  @override
  void dispose() {
    _services?.journal.removeListener(_load);
    _services?.localDay.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final store = context.services.journal;
    final entries = await store.entries();
    final customs = await store.customCategories();
    final data = _SummaryData(
      entries: [for (final e in entries) SummaryEntry.of(e)],
      currency: await store.currency() ?? 'USD',
      planMinor: await store.planMinor(),
      customs: {for (final c in customs) c.id: c},
      letGo: await store.letGoAmounts(),
      plans: await store.categoryPlans(),
      planOrder: usableCategories(
        hidden: await store.hiddenBuiltIns(),
        customs: customs,
        plus: true,
      ),
    );
    if (!mounted) return;
    setState(() => _data = data);
  }

  Period _current(PeriodKind kind) =>
      periodContaining(kind, context.services.localDay.todayWire);

  /// Week ↔ Month: from the current period to the other kind's current one;
  /// from an earlier one, to the period holding its first day.
  void _switchKind(PeriodKind kind) {
    if (kind == _kind) return;
    final shown = _shown;
    final next = shown == null || shown == _current(_kind)
        ? null
        : periodContaining(kind, shown.start);
    setState(() {
      _kind = kind;
      _shown = next == _current(kind) ? null : next;
    });
  }

  void _shift(Period from, int by) {
    final next = periodShift(from, by);
    setState(() => _shown = next == _current(_kind) ? null : next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final data = _data;
    return TestId.container(
      'summary-screen',
      child: Scaffold(
        appBar: AppBar(title: AppBarTitle(l10n.sumTitle)),
        body: data == null ? const SizedBox.shrink() : _body(context, data),
      ),
    );
  }

  Widget _body(BuildContext context, _SummaryData data) {
    final l10n = AppLocalizations.of(context);
    final today = context.services.localDay.todayWire;
    final current = _current(_kind);
    final shown = _shown;
    // A day change can't leave a period "after" today on screen.
    final period = shown == null || shown.start.compareTo(current.start) > 0
        ? current
        : shown;
    final s = summarize(
      period: period,
      today: today,
      entries: data.entries,
      planMinor: data.planMinor,
      locale: context.session.dateLocale,
      categoryLabel: (id) => categoryName(l10n, id, data.customs),
    );
    final week = _kind == PeriodKind.week;
    final locale = context.session.device.localeName;
    String money(int minor) => formatMoney(minor, data.currency, locale);
    final plan = data.planMinor;
    // Category plans (feature 37): the current month only.
    final planRows = categoryPlanRows(
      period: period,
      today: today,
      entries: data.entries,
      plans: data.plans,
      order: data.planOrder,
    );
    final plansCard = planRows.isEmpty
        ? null
        : _PlansCard(
            rows: planRows,
            label: (id) => categoryName(l10n, id, data.customs),
            money: money,
          );
    // Wants let go in the period (feature 35): a quiet line of their own,
    // never part of Spent, even in a period with nothing noted.
    final letGo = data.letGo.fold(
      0,
      (sum, l) => period.contains(l.day) ? sum + l.homeMinor : sum,
    );
    final letGoLine = letGo <= 0
        ? null
        : TestId.container(
            'sum-let-go',
            child: WholeWordsText(
              l10n.sumLetGo(money(letGo)),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          );
    // Feature 13: weeks only. The current week says "this time last week".
    final comparisons = week
        ? compareCategories(
            rows: s.categories,
            entries: data.entries,
            week: period,
            today: today,
          )
        : const <String, Comparison>{};
    final soFar = period.contains(today);
    String? compared(String id) => switch ((comparisons[id], soFar)) {
      (null, _) => null,
      (Comparison.more, false) => l10n.sumCompareMore,
      (Comparison.less, false) => l10n.sumCompareLess,
      (Comparison.same, false) => l10n.sumCompareSame,
      (Comparison.more, true) => l10n.sumCompareMoreSoFar,
      (Comparison.less, true) => l10n.sumCompareLessSoFar,
      (Comparison.same, true) => l10n.sumCompareSameSoFar,
    };

    return ListView(
      primary: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        PiggybowSegmented<PeriodKind>(
          segments: [
            ('sum-week', l10n.sumWeek, PeriodKind.week),
            ('sum-month', l10n.sumMonth, PeriodKind.month),
          ],
          selected: _kind,
          onSelected: _switchKind,
        ),
        const SizedBox(height: 8),
        _PeriodRow(
          label: s.label,
          prevLabel: week ? l10n.sumPrevWeek : l10n.sumPrevMonth,
          nextLabel: week ? l10n.sumNextWeek : l10n.sumNextMonth,
          onPrev: s.hasPrev ? () => _shift(period, -1) : null,
          onNext: s.hasNext ? () => _shift(period, 1) : null,
        ),
        const SizedBox(height: 8),
        if (s.isEmpty)
          TestId.container(
            'sum-empty',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                week ? l10n.sumEmptyWeek : l10n.sumEmptyMonth,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        if (s.isEmpty && letGoLine != null) letGoLine,
        // A month with nothing noted yet still shows its plans, at 0.
        if (s.isEmpty && plansCard != null) ...[
          const SizedBox(height: 12),
          plansCard,
        ],
        if (!s.isEmpty) ...[
          _Totals(spent: money(s.spentMinor), saved: money(s.savedMinor)),
          // Taken out of savings: its own quiet line, never netted.
          if (s.takenOutMinor > 0) ...[
            const SizedBox(height: 8),
            TestId.container(
              'sum-taken-out',
              child: WholeWordsText(
                l10n.takeOutSummary(money(s.takenOutMinor)),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          if (letGoLine != null) ...[const SizedBox(height: 8), letGoLine],
          if (s.planPercent != null && plan != null) ...[
            const SizedBox(height: 12),
            _PlanCard(amount: money(plan), percent: s.planPercent!),
          ],
          if (plansCard != null) ...[const SizedBox(height: 12), plansCard],
          if (s.categories.isNotEmpty) ...[
            const SizedBox(height: 12),
            _CategoryCard(
              rows: s.categories,
              label: (id) => categoryName(l10n, id, data.customs),
              money: money,
              percent: NumberFormat.percentPattern(intlNumberLocale(locale)),
              compared: compared,
            ),
          ],
          if (s.showWorth) ...[
            const SizedBox(height: 12),
            _WorthCard(
              line: l10n.sumWorthLine(s.worth, s.notSure, s.notReally),
            ),
          ],
        ],
        // Plus's Patterns (feature 20): the last 8 weeks, whatever period
        // is shown; the teaser without Plus; nothing in a build without it.
        PatternsCard(entries: data.entries, customs: data.customs),
      ],
    );
  }
}

/// The arrows and the period between them. An arrow at a bound is disabled,
/// never hidden, so the label stays put (decision 29).
class _PeriodRow extends StatelessWidget {
  const _PeriodRow({
    required this.label,
    required this.prevLabel,
    required this.nextLabel,
    required this.onPrev,
    required this.onNext,
  });

  final String label;
  final String prevLabel;
  final String nextLabel;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.w600);
    return Row(
      children: [
        TestId(
          'sum-prev',
          button: true,
          child: IconButton(
            tooltip: prevLabel,
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left),
          ),
        ),
        Expanded(
          child: TestId.container(
            'sum-period-label',
            child: WholeWordsText(
              label,
              style: style,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        TestId(
          'sum-next',
          button: true,
          child: IconButton(
            tooltip: nextLabel,
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right),
          ),
        ),
      ],
    );
  }
}

/// An amount on one line, made smaller rather than broken.
class _Amount extends StatelessWidget {
  const _Amount(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Text(text, style: style, maxLines: 1, softWrap: false),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.id, required this.children});

  final String id;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => TestId.container(
    id,
    child: Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

/// Spent and Saved side by side, or stacked full width when either total
/// would otherwise be shrunk below its size at 1× text to fit half the width
/// (a total near the maximum at large text, decision 58).
class _Totals extends StatelessWidget {
  const _Totals({required this.spent, required this.saved});

  final String spent;
  final String saved;

  static const _gap = 12.0;

  /// [_Section]'s padding, 16 dp a side.
  static const _padding = 32.0;

  /// Whether [amount] fits [width] at the person's text size, but no bigger
  /// than 1×: the size it is never shrunk below.
  static bool _fits(BuildContext context, String amount, double width) {
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(_TotalCard.amountStyle(Theme.of(context)));
    final painter = TextPainter(
      text: TextSpan(text: amount, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1),
      maxLines: 1,
    )..layout();
    final fits = painter.width <= width;
    painter.dispose();
    return fits;
  }

  /// Whether every word of [title] fits [width] whole at the person's own
  /// text size. A title is never shrunk: a long word (German's "Ausgegeben"
  /// at large text) stacks the cards instead.
  static bool _titleFits(BuildContext context, String title, double width) {
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(_TotalCard.titleStyle(Theme.of(context)));
    for (final word in title.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final fits = painter.width <= width;
      painter.dispose();
      if (!fits) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spentCard = _TotalCard(
      id: 'sum-spent',
      title: l10n.sumSpent,
      amount: spent,
    );
    final savedCard = _TotalCard(
      id: 'sum-saved',
      title: l10n.sumSaved,
      amount: saved,
      accent: true,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final half = (constraints.maxWidth - _gap) / 2 - _padding;
        if (_fits(context, spent, half) &&
            _fits(context, saved, half) &&
            _titleFits(context, l10n.sumSpent, half) &&
            _titleFits(context, l10n.sumSaved, half)) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: spentCard),
                const SizedBox(width: _gap),
                Expanded(child: savedCard),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [spentCard, const SizedBox(height: _gap), savedCard],
        );
      },
    );
  }
}

/// Spent or Saved for the period. Saved is in the accent, as on Home.
class _TotalCard extends StatelessWidget {
  const _TotalCard({
    required this.id,
    required this.title,
    required this.amount,
    this.accent = false,
  });

  final String id;
  final String title;
  final String amount;
  final bool accent;

  /// The title's style; [_Totals] measures with it.
  static TextStyle? titleStyle(ThemeData theme) => theme.textTheme.bodyMedium
      ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

  /// The total's style; [_Totals] measures with it (its colour aside).
  static TextStyle? amountStyle(ThemeData theme, {bool accent = false}) =>
      theme.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
        color: accent ? theme.colorScheme.primary : theme.colorScheme.onSurface,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Section(
      id: id,
      children: [
        // Plain Text (one word): the row sizes both cards to the taller one,
        // and a LayoutBuilder-based text can't report its height ahead.
        Text(title, style: titleStyle(theme)),
        const SizedBox(height: 2),
        _Amount(amount, style: amountStyle(theme, accent: accent)),
      ],
    );
  }
}

/// The weekly plan and its bar (the current week, with a plan set).
class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.amount, required this.percent});

  final String amount;
  final int percent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return _Section(
      id: 'sum-plan-bar',
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(l10n.sumPlan, style: theme.textTheme.titleSmall),
            _Amount(
              amount,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        PlanBar(percent: percent),
      ],
    );
  }
}

/// The current month's category plans (feature 37), in the categories'
/// order. Under a plan: the month's spends of it; at or past it, "Plan
/// reached" and a full bar, never an amount past the plan. The bar is the
/// accent, always, and silent: the words carry it. Each row reads as one.
class _PlansCard extends StatelessWidget {
  const _PlansCard({
    required this.rows,
    required this.label,
    required this.money,
  });

  final List<CategoryPlanRow> rows;
  final String Function(String id) label;
  final String Function(int minor) money;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return _Section(
      id: 'sum-plans',
      children: [
        Text(l10n.sumCatPlans, style: theme.textTheme.titleSmall),
        for (final row in rows) ...[
          const SizedBox(height: 10),
          TestId(
            'sum-plan-${row.categoryId}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(label(row.categoryId), style: theme.textTheme.bodyMedium),
                    WholeWordsText(
                      row.reached
                          ? l10n.sumCatPlanReached
                          : l10n.sumCatPlanProgress(
                              money(row.spentMinor),
                              money(row.planMinor),
                            ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                PlanBar(percent: row.percent),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Spending by category, largest first: each with its total and its whole
/// share of the period's spending (rounded down or up, never more; "<1%" under
/// 1%); the bars are scaled to the largest.
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.rows,
    required this.label,
    required this.money,
    required this.percent,
    required this.compared,
  });

  final List<CategoryRow> rows;
  final String Function(String id) label;
  final String Function(int minor) money;
  final NumberFormat percent;

  /// The category against the week before, in words (feature 13); null: no
  /// line.
  final String? Function(String id) compared;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final largest = rows.first.amountMinor;
    return _Section(
      id: 'sum-by-category',
      children: [
        Text(l10n.sumByCategory, style: theme.textTheme.titleSmall),
        for (final row in rows) ...[
          const SizedBox(height: 10),
          TestId.container(
            'sum-cat-${row.id}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(label(row.id), style: theme.textTheme.bodyMedium),
                    if (row.underOne)
                      // Under 1%: "<1%" on screen, "less than 1%" read aloud.
                      Semantics(
                        label: l10n.sumCategoryShare(
                          money(row.amountMinor),
                          l10n.sumCategoryUnderOneSpoken(percent.format(0.01)),
                        ),
                        child: ExcludeSemantics(
                          child: _Amount(
                            l10n.sumCategoryShare(
                              money(row.amountMinor),
                              l10n.sumCategoryUnderOne(percent.format(0.01)),
                            ),
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      )
                    else
                      _Amount(
                        // The whole percent (largest remainder), formatted for
                        // the locale; the double is for display only.
                        l10n.sumCategoryShare(
                          money(row.amountMinor),
                          percent.format(row.percent / 100),
                        ),
                        style: theme.textTheme.bodyMedium,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                // The bar's length only: no amount is ever read back from it.
                ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: largest == 0 ? 0 : row.amountMinor / largest,
                    color: theme.colorScheme.primary,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                if (compared(row.id) case final line?) ...[
                  const SizedBox(height: 4),
                  TestId(
                    'sum-cat-${row.id}-compare',
                    child: WholeWordsText(
                      line,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// How the period's spends felt (only when one of them has a feeling).
class _WorthCard extends StatelessWidget {
  const _WorthCard({required this.line});

  final String line;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return _Section(
      id: 'sum-worth',
      children: [
        Text(l10n.sumWorthTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          line,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
