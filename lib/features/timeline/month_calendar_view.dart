import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/app_dates.dart';
import '../../core/app_dialog.dart';
import '../../core/clock.dart' show parseWireDate, wireDate;
import '../../core/fit_text.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../journal/category.dart';
import '../../journal/entry.dart';
import '../../journal/goal.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../repeat/repeat.dart';
import '../../session/session_scope.dart';
import '../../summary/summary.dart'
    show PeriodKind, intlDateLocale, periodContaining;
import '../../theme/feeling_marks.dart';
import '../../timeline/month_calendar.dart';
import 'timeline_screen.dart' show TimelineDayHeader, TimelineRow;

/// Timeline's month calendar (feature 36, Plus): the month row, the weeks
/// from Monday, each day with its marks, and the legend. A tap on a day
/// opens its sheet. A day with nothing noted is just its number.
class MonthCalendarView extends StatefulWidget {
  const MonthCalendarView({
    super.key,
    required this.entries,
    required this.nothingDays,
  });

  final List<Entry> entries;
  final Set<String> nothingDays;

  @override
  State<MonthCalendarView> createState() => _MonthCalendarViewState();
}

class _MonthCalendarViewState extends State<MonthCalendarView> {
  /// The month shown (its first day); null is this month.
  String? _month;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final services = context.services;
    final dateLocale = context.session.dateLocale;
    final today = services.localDay.todayWire;
    final current = periodContaining(PeriodKind.month, today).start;
    final first =
        firstCalendarMonth(
          entries: widget.entries,
          nothingDays: widget.nothingDays,
        ) ??
        current;
    var shown = _month ?? current;
    if (shown.compareTo(current) > 0) shown = current;
    if (shown.compareTo(first) < 0) shown = first;
    final weeks = monthWeeks(
      month: shown,
      today: today,
      entries: widget.entries,
      nothingDays: widget.nothingDays,
    );
    String shift(int months) {
      final d = parseWireDate(shown)!;
      return periodContaining(
        PeriodKind.month,
        wireDate(DateTime(d.year, d.month + months)),
      ).start;
    }

    return TestId.container(
      'cal-view',
      child: ListView(
        primary: true,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
        children: [
          _MonthRow(
            label: AppDates.monthYear(dateLocale, parseWireDate(shown)!),
            prevLabel: l10n.sumPrevMonth,
            nextLabel: l10n.sumNextMonth,
            onPrev: shown.compareTo(first) > 0
                ? () => setState(() => _month = shift(-1))
                : null,
            onNext: shown.compareTo(current) < 0
                ? () => setState(() => _month = shift(1))
                : null,
          ),
          const SizedBox(height: 8),
          const _Weekdays(),
          const SizedBox(height: 4),
          for (final week in weeks)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final day in week)
                  Expanded(
                    child: day == null
                        ? const SizedBox.shrink()
                        : _DayCell(
                            day: day,
                            onTap: () => showAppSheet<void>(
                              context: context,
                              builder: (_) => _DaySheet(date: day.date),
                            ),
                          ),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          const _Legend(),
        ],
      ),
    );
  }

}

/// "‹ October 2026 ›", as Summary's month row: the arrows are disabled, not
/// hidden, at the oldest month and at this one.
class _MonthRow extends StatelessWidget {
  const _MonthRow({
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
    final style = Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600);
    return Row(
      children: [
        TestId(
          'cal-prev',
          button: true,
          child: IconButton(
            tooltip: prevLabel,
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left),
          ),
        ),
        Expanded(
          child: TestId.container(
            'cal-month',
            child: Semantics(
              header: true,
              child: WholeWordsText(
                label,
                style: style,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
        TestId(
          'cal-next',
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

/// The weekdays' initials, Monday first, in the phone's language. Silent:
/// each day's label names its weekday.
class _Weekdays extends StatelessWidget {
  const _Weekdays();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final format = DateFormat.EEEEE(intlDateLocale(context.session.dateLocale));
    // 5 October 2026 is a Monday.
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < DateTime.daysPerWeek; i++)
            Expanded(
              child: Text(
                format.format(DateTime(2026, 10, 5 + i)),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One day: its number, a ring when it's today, a small dot when it was
/// noted (or a small ring for "Nothing today"), and a mark for each feeling
/// its spends were given. One node for screen readers, which says it all
/// in words; a button unless the day is still to come.
class _DayCell extends StatelessWidget {
  const _DayCell({required this.day, required this.onTap});

  final CalendarDay day;
  final VoidCallback onTap;

  String _spoken(AppLocalizations l10n, String dateLocale, DateTime date) {
    final parts = [
      AppDates.dayLong(dateLocale, date, thisYear: date.year),
      if (day.isToday) l10n.tlToday,
      if (day.markedNothing)
        l10n.calMarkedNothing(l10n.nothingTodayButton)
      else if (day.noted)
        l10n.calNoted
      else if (!day.hasEntries && !day.future)
        l10n.calNothingNoted,
      for (final MapEntry(key: feeling, value: n) in day.felt.entries)
        switch (feeling) {
          Feeling.worthIt => l10n.calFeltWorth(n),
          Feeling.notSure => l10n.calFeltNotSure(n),
          Feeling.notReally => l10n.calFeltNotReally(n),
        },
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final date = parseWireDate(day.date)!;
    final spoken = _spoken(l10n, context.session.dateLocale, date);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // One line always: at large text in a narrow column, a little
          // smaller rather than "2" over "6".
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${date.day}',
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: day.future
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            height: 7,
            child: day.markedNothing
                ? Container(
                    key: const ValueKey('cal-nothing'),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: accent, width: 1.5),
                    ),
                  )
                : day.noted
                ? Container(
                    key: const ValueKey('cal-noted'),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  )
                : null,
          ),
          if (day.felt.isNotEmpty) ...[
            const SizedBox(height: 3),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 3,
              runSpacing: 2,
              children: [
                for (final f in day.felt.keys)
                  FeelingMark(f, key: ValueKey('cal-mark-${f.id}')),
              ],
            ),
          ],
        ],
      ),
    );
    final framed = day.isToday
        ? DecoratedBox(
            key: const ValueKey('cal-today'),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent, width: 1.5),
            ),
            child: content,
          )
        : content;
    final cell = Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(label: spoken, excludeSemantics: true, child: framed),
    );
    if (day.future) return TestId('cal-day-${day.date}', child: cell);
    return TestId(
      'cal-day-${day.date}',
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: cell,
        ),
      ),
    );
  }
}

/// What the marks mean, in the Add sheet's words.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return TestId.container(
      'cal-legend',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (final (feeling, word) in [
              (Feeling.worthIt, l10n.feelWorth),
              (Feeling.notSure, l10n.feelNotSure),
              (Feeling.notReally, l10n.feelNotReally),
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FeelingMark(feeling),
                  const SizedBox(width: 6),
                  Flexible(child: WholeWordsText(word, style: style)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A day's sheet: the day and its totals, then its entries as Timeline's
/// rows (a tap edits one, and the sheet follows); "You marked this day
/// “Nothing today”." or "Nothing noted this day." when it has none.
class _DaySheet extends StatefulWidget {
  const _DaySheet({required this.date});

  final String date;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> {
  AppServices? _services;
  List<Entry>? _entries;
  bool _marked = false;
  Map<String, Goal> _goals = const {};
  Map<String, CustomCategory> _customs = const {};
  Map<String, Repeat> _repeats = const {};
  String _home = 'USD';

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
    final entries = [
      for (final e in await store.entries())
        if (e.localDate == widget.date) e,
    ];
    final marked = (await store.nothingDays()).contains(widget.date);
    final goals = <String, Goal>{};
    for (final id in {for (final e in entries) ?e.goalId}) {
      final g = await store.goal(id);
      if (g != null) goals[id] = g;
    }
    final repeats = <String, Repeat>{};
    for (final id in {for (final e in entries) ?e.repeatId}) {
      final r = await store.repeat(id);
      if (r != null) repeats[id] = r;
    }
    final customs = {for (final c in await store.customCategories()) c.id: c};
    final home = await store.currency() ?? 'USD';
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _marked = marked;
      _goals = goals;
      _repeats = repeats;
      _customs = customs;
      _home = home;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final entries = _entries;
    final locale = context.session.device.localeName;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return TestId.container(
      'cal-day-sheet',
      child: SafeArea(
        child: entries == null
            ? const SizedBox(height: 120)
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TimelineDayHeader(
                      date: parseWireDate(widget.date)!,
                      entries: entries,
                      home: _home,
                    ),
                    for (final e in entries)
                      TimelineRow(
                        entry: e,
                        goal: _goals[e.goalId],
                        customs: _customs,
                        repeat: _repeats[e.repeatId],
                        locale: locale,
                        home: _home,
                      ),
                    if (entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: WholeWordsText(
                          _marked
                              ? l10n.calDayMarked(l10n.nothingTodayButton)
                              : l10n.calDayEmpty,
                          style: muted,
                        ),
                      ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
      ),
    );
  }
}
