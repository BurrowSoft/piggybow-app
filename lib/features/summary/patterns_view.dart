import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/button_label.dart';
import '../../core/button_pair.dart';
import '../../core/fit_text.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../journal/category.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../router.dart';
import '../../session/session_scope.dart';
import '../../summary/patterns.dart';
import '../../summary/summary.dart';
import '../plus/plus_screen.dart';
import '../shell/piggybow_back.dart';

// Feature 20, Patterns (a Plus perk; specs/insights-plan.md): the card at
// the end of Summary and its own screen. With Plus, how spends felt over the
// last 8 weeks; without it, a plain teaser once there's enough to go on, with
// "See Plus" and "Hide" (for good). A build without Plus shows nothing.

/// One pattern in words, never a number. A category is named as the app
/// shows it: a built-in's in the app's language, your own as typed
/// ([customs] by id).
String patternText(
  AppLocalizations l10n,
  FeelingPattern pattern, {
  required String dateLocale,
  required Map<String, CustomCategory> customs,
}) {
  String category(String id) => categoryName(l10n, id, customs);
  return switch (pattern.kind) {
    PatternKind.overallWorth => l10n.patternsOverallWorth,
    PatternKind.categoryWorth => l10n.patternsCategoryWorth(
      category(pattern.category!),
    ),
    PatternKind.categoryMixed => l10n.patternsCategoryMixed(
      category(pattern.category!),
    ),
    // Spanish and Portuguese write weekdays in lowercase ("sábado"), and the
    // line can start with one: its first letter is a capital, as a line's is.
    PatternKind.weekdayWorth => sentenceStart(
      l10n.patternsWeekdayWorth(
        // 1–7 January 2024 is Monday to Sunday.
        DateFormat.EEEE(
          intlDateLocale(dateLocale),
        ).format(DateTime.utc(2024, 1, pattern.weekday!)),
      ),
    ),
  };
}

/// [text] with its first letter as a capital; the rest as it is.
String sentenceStart(String text) {
  if (text.isEmpty) return text;
  final first = text.characters.first;
  return first.toUpperCase() + text.substring(first.length);
}

FeelingPatterns _patterns(
  BuildContext context,
  List<SummaryEntry> entries,
  Map<String, CustomCategory> customs,
) {
  final l10n = AppLocalizations.of(context);
  return feelingPatterns(
    entries: entries,
    today: context.services.localDay.todayWire,
    categoryLabel: (id) => categoryName(l10n, id, customs),
  );
}

/// The end of Summary: the first pattern with Plus, the teaser without it.
class PatternsCard extends StatefulWidget {
  const PatternsCard({
    super.key,
    required this.entries,
    required this.customs,
  });

  /// The whole journal, as Summary reads it (SummaryEntry.of).
  final List<SummaryEntry> entries;

  /// Your own categories, by id, for their names.
  final Map<String, CustomCategory> customs;

  @override
  State<PatternsCard> createState() => _PatternsCardState();
}

class _PatternsCardState extends State<PatternsCard> {
  @override
  Widget build(BuildContext context) {
    final plus = context.services.plus;
    if (plus == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: plus,
      builder: (context, _) {
        final result = _patterns(context, widget.entries, widget.customs);
        if (plus.active) {
          return _PlusCard(result: result, customs: widget.customs);
        }
        final prefs = context.session.prefs;
        if (result.state == PatternsState.notYet ||
            prefs.patternsTeaserHidden) {
          return const SizedBox.shrink();
        }
        return _Teaser(
          onHide: () async {
            await prefs.hidePatternsTeaser();
            if (mounted) setState(() {});
          },
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.id, required this.children});

  final String id;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TestId.container(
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
    ),
  );
}

TextStyle? _muted(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodyMedium?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
}

/// A pattern itself: in the page's ink, as Home's week card writes its
/// totals (bodyLarge alone is muted in this theme).
TextStyle? _ink(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodyLarge?.copyWith(
    color: theme.colorScheme.onSurface,
  );
}

class _PlusCard extends StatelessWidget {
  const _PlusCard({required this.result, required this.customs});

  final FeelingPatterns result;
  final Map<String, CustomCategory> customs;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final first = result.patterns.firstOrNull;
    return _Card(
      id: 'sum-patterns',
      children: [
        Text(l10n.sumPatterns, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        TestId(
          'sum-patterns-line',
          child: WholeWordsText(
            switch (result.state) {
              PatternsState.notYet => l10n.patternsNotYet,
              PatternsState.none => l10n.patternsNone,
              PatternsState.found => patternText(
                l10n,
                first!,
                dateLocale: context.session.dateLocale,
                customs: customs,
              ),
            },
            style: result.state == PatternsState.found
                ? _ink(context)
                : _muted(context),
          ),
        ),
        if (result.state == PatternsState.found)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TestId(
              'sum-patterns-see-all',
              button: true,
              child: TextButton(
                onPressed: () => context.push(SummaryRoutes.patterns),
                child: ButtonLabel(l10n.sumPatternsSeeAll),
              ),
            ),
          ),
      ],
    );
  }
}

/// Without Plus: what Patterns does, in general words. Never the person's own
/// patterns blurred, no lock, no count, no pop-up.
class _Teaser extends StatelessWidget {
  const _Teaser({this.onHide});

  /// Null on the Patterns screen: no "Hide" there.
  final VoidCallback? onHide;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final see = TestId(
      'sum-patterns-see-plus',
      button: true,
      child: FilledButton.tonal(
        // Tonal, quieter than the content: the theme's filled-button style
        // would otherwise give it the accent fill.
        style: FilledButton.styleFrom(
          backgroundColor: theme.colorScheme.secondaryContainer,
          foregroundColor: theme.colorScheme.onSecondaryContainer,
        ),
        onPressed: () => requirePlus(context),
        child: ButtonLabel(l10n.patternsPlusSee),
      ),
    );
    final hide = onHide;
    return _Card(
      id: 'sum-patterns-teaser',
      children: [
        Text(l10n.patternsPlusTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        WholeWordsText(l10n.patternsPlusBody, style: _muted(context)),
        const SizedBox(height: 8),
        if (hide == null)
          Align(alignment: AlignmentDirectional.centerEnd, child: see)
        else
          ButtonPair(
            secondary: TestId(
              'sum-patterns-hide',
              button: true,
              child: TextButton(
                onPressed: hide,
                child: ButtonLabel(l10n.patternsPlusHide),
              ),
            ),
            primary: see,
          ),
      ],
    );
  }
}

/// Summary → Patterns: up to 3 patterns, the window, and what was read.
class PatternsScreen extends StatefulWidget {
  const PatternsScreen({super.key});

  @override
  State<PatternsScreen> createState() => _PatternsScreenState();
}

class _PatternsScreenState extends State<PatternsScreen> {
  List<SummaryEntry>? _entries;
  Map<String, CustomCategory> _customs = const {};
  AppServices? _services;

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
    final customs = {for (final c in await store.customCategories()) c.id: c};
    if (!mounted) return;
    setState(() {
      // As Summary reads them, your own categories included.
      _entries = [for (final e in entries) SummaryEntry.of(e)];
      _customs = customs;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final entries = _entries;
    final plus = context.services.plus;
    return TestId.container(
      'patterns-screen',
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(l10n.sumPatterns),
          leadingWidth: 64,
          leading: PiggybowBack(id: 'patterns-back', to: l10n.tabSummary),
        ),
        body: entries == null
            ? const SizedBox.shrink()
            : ListenableBuilder(
                listenable: plus ?? const AlwaysStoppedAnimation(0),
                builder: (context, _) =>
                    _body(context, entries, plus?.active ?? false),
              ),
      ),
    );
  }

  Widget _body(BuildContext context, List<SummaryEntry> entries, bool plus) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final result = _patterns(context, entries, _customs);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // Plus ended while here: the teaser, never the patterns.
        if (!plus)
          const _Teaser()
        else ...[
          TestId(
            'patterns-window',
            child: Text(l10n.patternsWindow, style: _muted(context)),
          ),
          if (result.state == PatternsState.found)
            for (final (i, pattern) in result.patterns.indexed)
              _Card(
                id: 'patterns-line-$i',
                children: [
                  WholeWordsText(
                    patternText(
                      l10n,
                      pattern,
                      dateLocale: context.session.dateLocale,
                      customs: _customs,
                    ),
                    style: _ink(context),
                  ),
                ],
              )
          else
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TestId(
                result.state == PatternsState.notYet
                    ? 'patterns-not-yet'
                    : 'patterns-none',
                child: WholeWordsText(
                  result.state == PatternsState.notYet
                      ? l10n.patternsNotYet
                      : l10n.patternsNone,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            ),
          const SizedBox(height: 24),
          TestId(
            'patterns-privacy',
            child: WholeWordsText(
              l10n.patternsPrivacy,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
