import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/adaptive_choice.dart';
import '../../core/button_label.dart';
import '../../core/clock.dart';
import '../../core/day_label.dart';
import '../../core/focus_ring.dart';
import '../../core/segment_label.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../journal/category.dart';
import '../../journal/entry.dart';
import '../../journal/goal.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/money.dart';
import '../../repeat/repeat.dart';
import '../../router.dart';
import '../../session/session_scope.dart';
import '../../theme/theme.dart';
import '../add/add_again.dart';
import '../add/entry_sheet.dart';
import '../goal/take_out_sheet.dart';
import '../repeat/repeat_choice.dart';
import '../../core/fit_text.dart';
import '../plus/plus_screen.dart' show requirePlus;
import '../shell/tab_top.dart';
import 'month_calendar_view.dart';
import 'timeline_search.dart';

/// Every spend and save, newest day first, under day headers with that
/// day's totals; All / Spent / Saved, and a search of the notes and names
/// (feature 15). A row opens its Edit sheet; a long-press offers to add it
/// again today.
class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key});

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

enum _Filter { all, spent, saved }

class _TimelineScreenState extends State<TimelineScreen>
    with ScrollsToTopOnTabTap {
  _Filter _filter = _Filter.all;
  List<Entry>? _entries;
  Map<String, Goal> _goals = const {};

  /// Your own categories by id (Plus): a spend in one shows its name and icon.
  Map<String, CustomCategory> _customs = const {};

  /// The repeats that entries belong to (stopped ones too): their mark.
  Map<String, Repeat> _repeats = const {};

  /// The journal's home currency: the day's totals are in it.
  String _home = 'USD';
  AppServices? _services;

  /// The month calendar is shown (feature 36, Plus) instead of the list. Not
  /// stored: Timeline opens as the list.
  bool _calendar = false;

  /// The days marked "Nothing today", for the calendar.
  Set<String> _nothingDays = const {};

  /// The search field is open. It stays open, with what's typed, through
  /// sheets and tab switches; nothing of it is ever stored.
  bool _searching = false;
  final _query = TextEditingController();

  @override
  AppTab get tab => AppTab.timeline;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final services = _services = context.services;
      services.journal.addListener(_load);
      services.localDay.addListener(_load);
      services.plus?.addListener(_plusChanged);
      _load();
    });
  }

  @override
  void dispose() {
    _services?.journal.removeListener(_load);
    _services?.localDay.removeListener(_load);
    _services?.plus?.removeListener(_plusChanged);
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final store = context.services.journal;
    final entries = await store.entries();
    final home = await store.currency() ?? 'USD';
    final nothingDays = await store.nothingDays();
    final goals = <String, Goal>{};
    for (final id in {for (final e in entries) ?e.goalId}) {
      final g = await store.goal(id);
      if (g != null) goals[id] = g;
    }
    final customs = {for (final c in await store.customCategories()) c.id: c};
    final repeats = <String, Repeat>{};
    for (final id in {for (final e in entries) ?e.repeatId}) {
      final r = await store.repeat(id);
      if (r != null) repeats[id] = r;
    }
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _nothingDays = nothingDays;
      _home = home;
      _goals = goals;
      _customs = customs;
      // Nothing left to search: the field goes with the last entry.
      if (entries.isEmpty) _endSearch();
      _repeats = repeats;
    });
  }

  /// Plus ended with the calendar open: back to the list, as a Plus theme
  /// goes back to Strawberry.
  void _plusChanged() {
    if (!mounted) return;
    setState(() {
      if (!(_services?.plus?.active ?? false)) _calendar = false;
    });
  }

  /// The list, or the calendar: Plus's, so without it on, the paywall.
  Future<void> _toggleView() async {
    if (_calendar) {
      setState(() => _calendar = false);
      return;
    }
    if (!await requirePlus(context) || !mounted) return;
    setState(() => _calendar = true);
  }

  /// ✕ or back: what was typed is cleared, and the field closes.
  void _endSearch() {
    _searching = false;
    _query.clear();
  }

  /// What a search looks in: the note, and the name the row shows (a
  /// spend's category, built-in or your own, as you typed it; a save's goal,
  /// or the goal a take-out came out of).
  List<String> _searchTexts(Entry e, AppLocalizations l10n) => [
    e.note,
    if (e.type == EntryType.spent)
      categoryName(l10n, e.categoryId ?? '', _customs)
    else if (_goals[e.goalId] case final goal?)
      goal.name,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final all = _entries;
    final words = _searching ? searchWords(_query.text) : const <String>[];
    final shown = all == null
        ? null
        : [
            for (final e in all)
              if ((_filter == _Filter.all ||
                      (_filter == _Filter.spent) ==
                          (e.type == EntryType.spent)) &&
                  matchesSearch(words, _searchTexts(e, l10n)))
                e,
          ];
    return PopScope(
      // Back with the search open clears and closes it, on Timeline.
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) setState(_endSearch);
      },
      child: TestId.container(
        'timeline-screen',
        child: _scaffold(context, l10n, all, shown, words),
      ),
    );
  }

  Widget _scaffold(
    BuildContext context,
    AppLocalizations l10n,
    List<Entry>? all,
    List<Entry>? shown,
    List<String> words,
  ) => Scaffold(
        appBar: AppBar(
          title: AppBarTitle(l10n.tlTitle),
          actions: [
            // The calendar (feature 36): in builds with Plus, with something
            // to show; not while a search is open.
            if (all != null &&
                all.isNotEmpty &&
                !_searching &&
                context.services.plus != null)
              TestId(
                'tl-view',
                button: true,
                child: IconButton(
                  tooltip: _calendar ? l10n.tlViewList : l10n.tlViewCalendar,
                  onPressed: _toggleView,
                  icon: Icon(
                    _calendar ? Icons.view_list : Icons.calendar_month,
                  ),
                ),
              ),
            // Nothing to search on the empty Timeline; none while it's open,
            // nor in the calendar.
            if (all != null && all.isNotEmpty && !_searching && !_calendar)
              TestId(
                'tl-search',
                button: true,
                child: IconButton(
                  tooltip: l10n.tlSearch,
                  onPressed: () => setState(() => _searching = true),
                  icon: const Icon(Icons.search),
                ),
              ),
          ],
        ),
        floatingActionButton: all == null || all.isEmpty
            ? null
            : TestId(
                'tl-add',
                button: true,
                child: FloatingActionButton(
                  // Its own tag: Home's Add button is alive in the shell too.
                  heroTag: 'tl-add',
                  tooltip: l10n.addSheetLabel,
                  onPressed: () => showEntrySheet(context),
                  child: const Icon(Icons.add),
                ),
              ),
        body: all == null
            ? const SizedBox.shrink()
            : all.isEmpty
            ? const _Empty()
            : _calendar
            ? MonthCalendarView(entries: all, nothingDays: _nothingDays)
            : Column(
                children: [
                  if (_searching)
                    _SearchField(
                      controller: _query,
                      onChanged: () => setState(() {}),
                      onClose: () => setState(_endSearch),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    // A pill while its labels fit at 0.75 or more, all at
                    // one size, else chips at full size (decision 121).
                    child: AdaptiveChoice<_Filter>(
                      choices: [
                        for (final (f, label) in [
                          (_Filter.all, l10n.tlAll),
                          (_Filter.spent, l10n.tlSpent),
                          (_Filter.saved, l10n.tlSaved),
                        ])
                          ('tl-filter-${f.name}', label, f),
                      ],
                      selected: _filter,
                      onSelected: (f) => setState(() => _filter = f),
                      labelRoom: (context, width) =>
                          segmentedButtonLabelRoom(context, width, 3),
                      pill: (context) => SegmentedButton<_Filter>(
                        showSelectedIcon: false,
                        segments: [
                          for (final (f, label) in [
                            (_Filter.all, l10n.tlAll),
                            (_Filter.spent, l10n.tlSpent),
                            (_Filter.saved, l10n.tlSaved),
                          ])
                            ButtonSegment(
                              value: f,
                              label: TestId(
                                'tl-filter-${f.name}',
                                button: true,
                                selected: _filter == f,
                                // One line, whole, all three at one size.
                                child: SegmentLabel(
                                  label,
                                  all: [l10n.tlAll, l10n.tlSpent, l10n.tlSaved],
                                ),
                              ),
                            ),
                        ],
                        selected: {_filter},
                        onSelectionChanged: (s) =>
                            setState(() => _filter = s.first),
                      ),
                    ),
                  ),
                  Expanded(
                    // A search that finds nothing says so; a filter alone
                    // that leaves nothing stays as it was.
                    child: shown!.isEmpty && words.isNotEmpty
                        ? const _NoMatch()
                        : _Days(
                            entries: shown,
                            goals: _goals,
                            customs: _customs,
                            repeats: _repeats,
                            home: _home,
                          ),
                  ),
                ],
              ),
      );
}

/// The search field, full width under the app bar (feature 15): what's
/// typed filters the list at once; ✕ clears it and closes the field.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 4, 8),
      // A container, not merged: merged, the field's node took in the ✕ as
      // well, and "Close search" was no button of its own for TalkBack or
      // Maestro.
      child: TestId.container(
        'tl-search-field',
        child: TextField(
          controller: controller,
          // Keyboard learning off, as on every field (#75).
          enableIMEPersonalizedLearning: false,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: context.inputText,
          onChanged: (_) => onChanged(),
          decoration: InputDecoration(
            // Whole at large text: it wraps rather than being cut. Once
            // something is typed it's gone (as a hint would be anyway), so
            // the field is one line; emptied, it's back.
            hintText: controller.text.isEmpty ? l10n.tlSearchHint : null,
            hintMaxLines: 3,
            suffixIcon: TestId(
              'tl-search-close',
              button: true,
              child: IconButton(
                tooltip: l10n.tlSearchClose,
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A search that matches nothing: said plainly where the list would be, and
/// read out.
class _NoMatch extends StatelessWidget {
  const _NoMatch();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: TestId(
          'tl-no-match',
          child: Semantics(
            liveRegion: true,
            child: Text(
              AppLocalizations.of(context).tlNoMatch,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The entries (newest day first) as one lazily built list: each day's
/// header, then its rows. Only what is on screen is built, even for a
/// thousand entries on one day.
class _Days extends StatelessWidget {
  const _Days({
    required this.entries,
    required this.goals,
    required this.customs,
    required this.repeats,
    required this.home,
  });

  final List<Entry> entries;
  final Map<String, Goal> goals;
  final Map<String, CustomCategory> customs;
  final Map<String, Repeat> repeats;

  /// The journal's home currency, for the days' totals.
  final String home;

  @override
  Widget build(BuildContext context) {
    final days = <String, List<Entry>>{};
    for (final e in entries) {
      (days[e.localDate] ??= []).add(e);
    }
    final items = <_Item>[
      for (final MapEntry(key: day, value: list) in days.entries) ...[
        _DayItem(parseWireDate(day)!, list),
        for (final e in list) _RowItem(e),
      ],
    ];
    final locale = context.session.device.localeName;
    return ListView.builder(
      primary: true,
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: items.length,
      itemBuilder: (context, i) => switch (items[i]) {
        _DayItem(:final date, :final entries) => TimelineDayHeader(
          date: date,
          entries: entries,
          home: home,
        ),
        _RowItem(:final entry) => TimelineRow(
          entry: entry,
          goal: goals[entry.goalId],
          customs: customs,
          repeat: repeats[entry.repeatId],
          locale: locale,
          home: home,
        ),
      },
    );
  }
}

/// One line of the Timeline's list: a day's header, or an entry.
sealed class _Item {
  const _Item();
}

class _DayItem extends _Item {
  const _DayItem(this.date, this.entries);

  final DateTime date;
  final List<Entry> entries;
}

class _RowItem extends _Item {
  const _RowItem(this.entry);

  final Entry entry;
}

/// Today, Yesterday or the date, with that day's totals.
class TimelineDayHeader extends StatelessWidget {
  const TimelineDayHeader({super.key, required this.date, required this.entries, required this.home});

  final DateTime date;
  final List<Entry> entries;

  /// The journal's home currency: the totals are in it.
  final String home;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = context.session.device.localeName;
    final today = context.services.localDay.today;
    final label = dayLabel(
      l10n,
      context.session.dateLocale,
      date,
      today: today,
    );
    // The day's totals in integer minor units of the home currency (an
    // amount in another one, converted); only the ones that aren't 0.
    final currency = home;
    var spent = 0, saved = 0;
    // Money taken out of savings is in neither total (its row shows it).
    for (final e in entries) {
      if (e.type == EntryType.spent) {
        spent += e.homeMinor;
      } else if (e.type == EntryType.saved) {
        saved += e.homeMinor;
      }
    }
    final totals = [
      if (spent > 0) l10n.tlDaySpent(formatMoney(spent, currency, locale)),
      if (saved > 0) l10n.tlDaySaved(formatMoney(saved, currency, locale)),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Semantics(
            header: true,
            child: Text(label, style: theme.textTheme.titleSmall),
          ),
          Text(
            totals,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class TimelineRow extends StatelessWidget {
  const TimelineRow({
    super.key,
    required this.entry,
    required this.goal,
    required this.customs,
    required this.repeat,
    required this.locale,
    required this.home,
  });

  final Entry entry;
  final Goal? goal;
  final Map<String, CustomCategory> customs;

  /// The repeat the entry belongs to, if any: a small repeat mark after its
  /// name, read out as "Repeats every month" (or week).
  final Repeat? repeat;
  final String locale;

  /// The journal's home currency: an entry in another one shows its amount
  /// there too, under its own (feature 19).
  final String home;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final e = entry;
    final money = formatMoney(e.amountMinor, e.currency, locale);
    final String title;
    final String? subtitle;
    final Widget icon;
    final Widget ownAmount;
    if (e.type == EntryType.spent) {
      // A built-in's name, or your own category's (Plus).
      final categoryId = e.categoryId!;
      final category = categoryName(l10n, categoryId, customs);
      final feeling = switch (e.feeling) {
        Feeling.worthIt => l10n.feelWorth,
        Feeling.notSure => l10n.feelNotSure,
        Feeling.notReally => l10n.feelNotReally,
        null => null,
      };
      // The category once. Under a note: "category · feeling". With no
      // note the category is the title, and the feeling, if any, the only
      // line under it (none: one line).
      title = e.note.isNotEmpty ? e.note : category;
      subtitle = e.note.isNotEmpty ? [category, ?feeling].join(' · ') : feeling;
      icon = Icon(
        categoryIcon(categoryId, customs),
        color: theme.colorScheme.onSurfaceVariant,
      );
      // Spends in ink: never red, never a minus sign.
      ownAmount = Text(
        money,
        maxLines: 1,
        softWrap: false,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurface,
        ),
      );
    } else if (e.type == EntryType.withdraw) {
      final takenOut = goal == null
          ? l10n.goalTakenOutRow
          : l10n.tlTakenOutOf(goal!.name);
      title = e.note.isNotEmpty ? e.note : takenOut;
      subtitle = e.note.isNotEmpty ? takenOut : null;
      icon = const _MiniRainbow();
      // Taken out of savings: in ink, never red; a minus, as it goes down.
      ownAmount = Text(
        '$minusSign$money',
        maxLines: 1,
        softWrap: false,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurface,
        ),
      );
    } else {
      final savedFor = goal == null
          ? l10n.tlSavedRow
          : l10n.tlSavedFor(goal!.name);
      title = e.note.isNotEmpty ? e.note : savedFor;
      subtitle = e.note.isNotEmpty ? savedFor : null;
      icon = const _MiniRainbow();
      ownAmount = Text(
        '+$money',
        maxLines: 1,
        softWrap: false,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      );
    }
    final takenOutOf = e.type == EntryType.withdraw ? goal : null;
    // In another currency: "€12.34", and under it, muted, "= ฿482.74".
    final Widget amount = e.convertedMinor == null
        ? ownAmount
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ownAmount,
              Text(
                l10n.addConverted(formatMoney(e.homeMinor, home, locale)),
                maxLines: 1,
                softWrap: false,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
    return TestId(
      'tl-row-${e.id}',
      button: true,
      child: FocusRing(builder: (_, focus) => InkWell(
        focusNode: focus,
        // A withdrawal opens its own sheet (out of its goal).
        onTap: takenOutOf != null
            ? () => showTakeOutSheet(context, goal: takenOutOf, editing: e)
            : e.type == EntryType.withdraw
            ? null
            : () => showEntrySheet(context, editing: e),
        // Add again today (a save only while its goal is still active; a
        // spend in a category of your own only with Plus).
        onLongPress: canAddAgain(e, goal, plus: context.services.plus?.active ?? false)
            ? () => offerAddAgain(context, e)
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: LayoutBuilder(
              builder: (context, box) {
                // At large text the amount gets its own line under the note,
                // so the note keeps room for whole words.
                final stacked =
                    MediaQuery.textScalerOf(context).scale(1) >= 1.3;
                // One line; a very large amount gets smaller rather than
                // pushing the note out.
                final oneLine = FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: amount,
                );
                // With the amount on its own line, the note and its line
                // below take the row less the icon: a word too long for it
                // (Spanish "Supermercado" at large text) gets just smaller
                // enough to stay whole, as titles do.
                final titleStyle = theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurface,
                );
                final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                );
                TextScaler? whole(String text, TextStyle? style) => stacked
                    ? wholeWordsScaler(
                        context,
                        texts: [text],
                        style: style,
                        available: box.maxWidth - 44,
                      )
                    : null;
                return Row(
                  children: [
                    SizedBox(width: 32, child: Center(child: icon)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // In ink: the theme's bodyLarge is muted. A
                          // repeat's mark follows the name (a WidgetSpan
                          // scales with the text).
                          Text.rich(
                            TextSpan(
                              text: title,
                              children: [
                                if (repeat case final r?)
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                        start: 6,
                                      ),
                                      child: Icon(
                                        Icons.repeat,
                                        size: 16,
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                        semanticLabel: repeatA11y(
                                          l10n,
                                          r.schedule.kind,
                                        ),
                                      ),
                                    ),
                                  ),
                                // Feature 43: a small receipt mark when the
                                // entry has a photo (never the photo here).
                                if (e.photo != null)
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                        start: 6,
                                      ),
                                      child: Icon(
                                        Icons.receipt_long_outlined,
                                        size: 16,
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                        semanticLabel: l10n.tlRowHasPhoto,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            style: titleStyle,
                            textScaler: whole(title, titleStyle),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle,
                              style: subtitleStyle,
                              textScaler: whole(subtitle, subtitleStyle),
                            ),
                          if (stacked)
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: oneLine,
                            ),
                        ],
                      ),
                    ),
                    if (!stacked) ...[
                      const SizedBox(width: 12),
                      // At most half the row.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                        child: oneLine,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      )),
    );
  }
}

/// A save's icon: three small arcs (decorative).
class _MiniRainbow extends StatelessWidget {
  const _MiniRainbow();

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: SizedBox(
      width: 24,
      height: 14,
      child: CustomPaint(painter: _MiniRainbowPainter()),
    ),
  );
}

class _MiniRainbowPainter extends CustomPainter {
  const _MiniRainbowPainter();

  static const _colours = [
    Color(0xFFE27D9A),
    Color(0xFFF2A07B),
    Color(0xFFF3C24F),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height);
    for (final (i, c) in _colours.indexed) {
      final r = size.width / 2 - 1.5 - i * 3.5;
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: r),
        3.14159265,
        3.14159265,
        false,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_MiniRainbowPainter oldDelegate) => false;
}

/// No entries yet: the pig (calm) and a way to add the first one.
class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: SvgPicture.asset('assets/pig/pig-calm.svg', height: 140),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.tlEmptyTitle,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.tlEmptyBody,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            TestId(
              'tl-empty-add',
              button: true,
              child: FilledButton(
                onPressed: () => showEntrySheet(context),
                child: ButtonLabel(l10n.tlEmptyButton),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
