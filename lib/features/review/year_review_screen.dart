import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/app_dates.dart';
import '../../core/button_label.dart';
import '../../core/fit_text.dart';
import '../../core/percent.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../journal/category.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/money.dart';
import '../../pig/pig_mood.dart';
import '../../session/app_session.dart' show Routes;
import '../../session/session_scope.dart';
import '../../summary/summary.dart' show intlDateLocale;
import '../../summary/year_review.dart';
import '../../theme/theme.dart';
import '../goal/rainbow.dart';
import '../pig/pig_view.dart';
import '../summary/patterns_view.dart' show sentenceStart;
import 'year_share.dart';

/// What [card] says: its title and its line, in [l10n]'s words. Money and
/// percents as the phone's region writes them ([locale]), years and months
/// in [dateLocale]; the pig is "your pig" when it has no name.
({String title, String line}) reviewCardText(
  AppLocalizations l10n,
  YearReview review,
  ReviewCard card, {
  required String currency,
  required String locale,
  required String dateLocale,
  required Map<String, CustomCategory> customs,
}) {
  String year(int y) => AppDates.year(dateLocale, y);
  return switch (card) {
    ReviewCard.intro => (
      title: l10n.yirHomeTitle(
        year(review.year),
        review.pigName ?? l10n.yirYourPig,
      ),
      line: l10n.yirIntroLine,
    ),
    ReviewCard.noted => (
      title: l10n.yirNotedTitle(review.entries),
      line: l10n.yirNotedLine(review.days),
    ),
    ReviewCard.saved => (
      title: l10n.yirSavedTitle(
        formatMoney(review.savedMinor, currency, locale),
      ),
      line: l10n.yirSavedLine,
    ),
    ReviewCard.worth => (
      title: l10n.yirWorthTitle(
        categoryName(l10n, review.worthCategoryId ?? '', customs),
      ),
      line: l10n.yirWorthLine(review.worthCount),
    ),
    ReviewCard.goalsReached => (
      title: l10n.yirGoalsTitle(review.goalsReached.length),
      line: reviewGoalNames(l10n, review.goalsReached),
    ),
    ReviewCard.goalProgress => (
      title: l10n.yirGoalProgressTitle(
        review.goalProgress?.name ?? '',
        formatPercent(review.goalProgress?.percent ?? 0, locale),
      ),
      line: l10n.yirGoalProgressLine,
    ),
    // Some languages write a month in lowercase, and the line can start
    // with one: its first letter is a capital, as a line's is.
    ReviewCard.calm => (
      title: sentenceStart(
        l10n.yirCalmTitle(
          DateFormat.MMMM(
            intlDateLocale(dateLocale),
          ).format(review.calmMonth ?? DateTime(review.year)),
        ),
      ),
      line: l10n.yirCalmLine,
    ),
    ReviewCard.thanks => (
      title: l10n.yirThanksTitle,
      line: l10n.yirThanksLine(year(review.year + 1)),
    ),
  };
}

/// The goals reached, by name: one alone, two or three in the language's own
/// list words, and from four on, the first three and how many more.
String reviewGoalNames(AppLocalizations l10n, List<String> names) =>
    switch (names) {
      [] => '',
      [final one] => one,
      [final first, final second] => l10n.yirGoalNamesTwo(first, second),
      [final first, final second, final third] => l10n.yirGoalNamesThree(
        first,
        second,
        third,
      ),
      [final first, final second, final third, ...] => l10n.yirGoalMore(
        first,
        second,
        third,
        names.length - 3,
      ),
    };

/// The year in review (feature 45), over whichever tab opened it: its cards
/// one at a time, full screen. A tap or a swipe goes forward or back, and so
/// do the arrows under them; nothing moves on by itself, so a screen reader
/// and reduce-motion are fine. The × closes it from any card. It reads the
/// journal itself when it opens, by the phone's own today.
class YearReviewScreen extends StatefulWidget {
  const YearReviewScreen({super.key});

  @override
  State<YearReviewScreen> createState() => _YearReviewScreenState();
}

/// What the cards show, read once as the review opens.
class _ReviewData {
  const _ReviewData({
    required this.review,
    required this.currency,
    required this.customs,
  });

  final YearReview review;
  final String currency;

  /// Your own categories by id: the worth-it one may be one of them.
  final Map<String, CustomCategory> customs;
}

class _YearReviewScreenState extends State<YearReviewScreen> {
  final _pages = PageController();

  /// Null until read, and when there's no review today (its days are over,
  /// or a link opened it): then only the × shows.
  _ReviewData? _data;
  var _index = 0;

  /// The → under the cards, and "Share my year" on the last card: when →
  /// turns off there, its focus moves to Share.
  final _nextFocus = FocusNode(debugLabel: 'yir-next');
  final _shareFocus = FocusNode(debugLabel: 'yir-share');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _pages.dispose();
    _nextFocus.dispose();
    _shareFocus.dispose();
    super.dispose();
  }

  /// Card [i] is on screen. On the last card → turns off: if it had the
  /// focus, Share my year takes it, not the top of the screen.
  void _onCard(int i, int count) {
    final toShare = i == count - 1 && _nextFocus.hasPrimaryFocus;
    setState(() => _index = i);
    if (toShare) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _shareFocus.requestFocus();
      });
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final services = context.services;
    final pigName = context.readSession.pigName;
    final store = services.journal;
    final entries = await store.entries();
    final goals = await store.goals();
    final currency = await store.currency() ?? 'USD';
    final customs = {for (final c in await store.customCategories()) c.id: c};
    final review = yearReviewOn(
      today: services.localDay.today,
      entries: entries,
      goals: goals,
      zone: services.localDay.zone,
      pigName: pigName,
    );
    if (!mounted) return;
    setState(() {
      _data = review == null
          ? null
          : _ReviewData(review: review, currency: currency, customs: customs);
    });
  }

  /// To card [to], if there's one: a slide, or straight there under
  /// reduce-motion.
  void _go(int to) {
    final count = _data?.review.cards.length ?? 0;
    if (to < 0 || to >= count || !_pages.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(to);
    } else {
      unawaited(
        _pages.animateToPage(
          to,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  void _back() => _go(_index - 1);

  void _next() => _go(_index + 1);

  /// Back to whichever tab opened it (Home, when a link did).
  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.home);
    }
  }

  /// The share preview, over the review: back to the last card after.
  void _share(_ReviewData data) => unawaited(
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            YearShareScreen(review: data.review, currency: data.currency),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final data = _data;
    final cards = data?.review.cards ?? const <ReviewCard>[];
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return TestId.container(
      'yir-screen',
      // The ← and → keys turn the cards from anywhere on the screen (swapped
      // in a right-to-left language), even before a Tab: the screen holds
      // the focus until a button takes it. ↑ and ↓ still move the focus.
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): rtl ? _next : _back,
          const SingleActivator(LogicalKeyboardKey.arrowRight): rtl ? _back : _next,
        },
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          includeSemantics: false,
          child: _scaffold(context, l10n, data, cards),
        ),
      ),
    );
  }

  Widget _scaffold(
    BuildContext context,
    AppLocalizations l10n,
    _ReviewData? data,
    List<ReviewCard> cards,
  ) {
    return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              // The × on every card.
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TestId(
                  'yir-close',
                  button: true,
                  child: IconButton(
                    onPressed: _close,
                    tooltip: l10n.yirClose,
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
              if (data != null) ...[
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => _onCard(i, cards.length),
                    children: [
                      for (final card in cards)
                        _ReviewPage(
                          card: card,
                          data: data,
                          onBack: _back,
                          onNext: _next,
                          onShare: () => _share(data),
                          onDone: _close,
                          shareFocus: _shareFocus,
                        ),
                    ],
                  ),
                ),
                _ReviewNav(
                  index: _index,
                  count: cards.length,
                  onBack: _back,
                  onNext: _next,
                  nextFocus: _nextFocus,
                ),
              ],
            ],
          ),
        ),
      );
  }
}

/// One card: its picture, its title and its line, centred, scrolling when
/// large text needs it. A tap on its first third (by reading direction) goes
/// back, anywhere else forward; a button on it is its own. The last card
/// has "Share my year" and Done.
class _ReviewPage extends StatelessWidget {
  const _ReviewPage({
    required this.card,
    required this.data,
    required this.onBack,
    required this.onNext,
    required this.onShare,
    required this.onDone,
    required this.shareFocus,
  });

  final ReviewCard card;
  final _ReviewData data;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final VoidCallback onShare;
  final VoidCallback onDone;

  /// Share my year's focus, on the last card.
  final FocusNode shareFocus;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = context.session;
    final text = reviewCardText(
      l10n,
      data.review,
      card,
      currency: data.currency,
      locale: session.device.localeName,
      dateLocale: session.dateLocale,
      customs: data.customs,
    );
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return TestId.container(
      'yir-card-${card.id}',
      child: LayoutBuilder(
        builder: (context, box) => GestureDetector(
          // The taps are for the eyes and fingers; TalkBack has the arrows
          // and the pages' own scroll.
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: (tap) {
            final third = box.maxWidth / 3;
            final x = tap.localPosition.dx;
            if (rtl ? x > box.maxWidth - third : x < third) {
              onBack();
            } else {
              onNext();
            }
          },
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0.0, box.maxHeight - 16),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: _picture()),
                    const SizedBox(height: 24),
                    // Whole words at any size: an amount or a long name
                    // gets smaller rather than broken.
                    WholeWordsText(
                      text.title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 12),
                    WholeWordsText(
                      text.line,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                    if (card == ReviewCard.thanks) ...[
                      const SizedBox(height: 24),
                      TestId(
                        'yir-share',
                        button: true,
                        child: FilledButton(
                          focusNode: shareFocus,
                          onPressed: onShare,
                          child: ButtonLabel(l10n.yirShare),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TestId(
                        'yir-done',
                        button: true,
                        child: TextButton(
                          onPressed: onDone,
                          child: ButtonLabel(l10n.yirDone),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The delighted pig first and last, the calm pig for the calm month, a
  /// goal's rainbow for the goals; the others their icon on one of the
  /// rainbow's colours. Each is decorative: the words say it all.
  Widget _picture() {
    final review = data.review;
    return switch (card) {
      ReviewCard.intro || ReviewCard.thanks => const PigView(
        mood: PigMood.delighted,
        size: 140,
      ),
      ReviewCard.calm => const PigView(mood: PigMood.calm, size: 140),
      ReviewCard.noted => _Badge(
        icon: Icons.edit_note,
        colour: Rainbow.arcColours[0],
      ),
      ReviewCard.saved => _Badge(
        icon: Icons.savings,
        colour: Rainbow.arcColours[1],
      ),
      ReviewCard.worth => _Badge(
        icon: categoryIcon(review.worthCategoryId ?? '', data.customs),
        colour: Rainbow.arcColours[2],
      ),
      ReviewCard.goalsReached => const SizedBox(
        width: 200,
        child: Rainbow(percent: 100),
      ),
      ReviewCard.goalProgress => SizedBox(
        width: 200,
        child: Rainbow(percent: review.goalProgress?.percent ?? 0),
      ),
    };
  }
}

/// A card's picture where there's no pig or rainbow: its icon in ink on one
/// of the rainbow's colours.
class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.colour});

  final IconData icon;
  final Color colour;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
      child: SizedBox.square(
        dimension: 112,
        child: Center(
          child: Icon(icon, size: 56, color: PiggybowColors.ink),
        ),
      ),
    ),
  );
}

/// Under the cards: back, where you are, and forward. The arrows are the
/// way through for TalkBack and switch access, beside the taps and swipes;
/// the dots are decorative (the cards' words say it all).
class _ReviewNav extends StatelessWidget {
  const _ReviewNav({
    required this.index,
    required this.count,
    required this.onBack,
    required this.onNext,
    required this.nextFocus,
  });

  final int index;
  final int count;
  final VoidCallback onBack;
  final VoidCallback onNext;

  /// →'s focus, so the last card can hand it on to Share my year.
  final FocusNode nextFocus;

  @override
  Widget build(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(
        children: [
          TestId(
            'yir-back',
            button: true,
            child: IconButton(
              onPressed: index > 0 ? onBack : null,
              tooltip: material.previousPageTooltip,
              icon: const Icon(Icons.arrow_back),
            ),
          ),
          Expanded(
            child: ExcludeSemantics(
              child: _Dots(index: index, count: count),
            ),
          ),
          TestId(
            'yir-next',
            button: true,
            child: IconButton(
              focusNode: nextFocus,
              onPressed: index < count - 1 ? onNext : null,
              tooltip: material.nextPageTooltip,
              icon: const Icon(Icons.arrow_forward),
            ),
          ),
        ],
      ),
    );
  }
}

/// One dot per card, the current one larger and in the rainbow's colour for
/// its place, so the colour moves along the rainbow card by card.
class _Dots extends StatelessWidget {
  const _Dots({required this.index, required this.count});

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final track = context.palette.rainbowTrack;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < count; i++)
          DecoratedBox(
            decoration: BoxDecoration(
              color: i == index
                  ? Rainbow.arcColours[i % Rainbow.arcColours.length]
                  : track,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(dimension: i == index ? 12 : 8),
          ),
      ],
    );
  }
}
