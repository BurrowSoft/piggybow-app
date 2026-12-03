import 'package:flutter/material.dart';

import '../../challenges/challenges.dart' show ChallengeKind;
import '../../core/action_snack.dart';
import '../../core/app_dates.dart';
import '../../core/app_dialog.dart';
import '../../core/button_label.dart';
import '../../core/button_pair.dart';
import '../../core/clock.dart';
import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/labeled_field.dart';
import '../../core/line_breaks.dart';
import '../../core/menu_item.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/currency.dart';
import '../../money/money.dart';
import '../../session/session_scope.dart';
import '../../theme/theme.dart';
import '../../wants/want.dart';
import '../add/entry_sheet.dart'
    show AmountInputFormatter, EntryPrefill, showEntrySheet;

/// Me → Money → Wait list (feature 35): want something, give it a day or a
/// week; when it's due, Home asks once whether it's still wanted. Here: the
/// wants waiting, oldest first, each answerable early; "Add something";
/// Remove with Undo. Answered wants aren't listed (Summary and the letter
/// keep what was let go).
class WantsScreen extends StatefulWidget {
  const WantsScreen({super.key});

  @override
  State<WantsScreen> createState() => _WantsScreenState();
}

class _WantsScreenState extends State<WantsScreen> {
  List<Want>? _waiting;

  /// Wait a day before 3 wants is on (feature 41): a line says so.
  bool _counts = false;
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
    final store = _services?.journal;
    if (store == null) return;
    final all = await store.wants();
    final counts =
        (await store.activeChallenge())?.kind == ChallengeKind.waitWants;
    if (!mounted) return;
    setState(() {
      _waiting = [for (final w in all) if (w.waiting) w];
      _counts = counts;
    });
  }

  /// Remove: off the list, with Undo in a snack bar.
  Future<void> _remove(Want want) async {
    final services = context.services;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    // After a key, where the focus goes once the message closes (F-UNDO-1):
    // the row Undo puts back, else the one now in its place, the one above,
    // or Add.
    final rows = [for (final w in _waiting ?? const <Want>[]) w.id];
    final at = rows.indexOf(want.id);
    final removed = await services.journal.removeWant(want.id);
    if (removed == null || messenger == null || !messenger.mounted) return;
    await showActionSnack(
      messenger,
      key: ValueKey('want-removed-${want.id}'),
      lines: [l10n.waitRemoved],
      action: l10n.undo,
      actionId: 'wants-undo',
      onAction: () => services.journal.restoreWant(removed),
      focusAfter: ActionSnackFocus(
        used: ['want-row-${want.id}'],
        otherwise: [
          if (at >= 0 && at + 1 < rows.length) 'want-row-${rows[at + 1]}',
          if (at > 0) 'want-row-${rows[at - 1]}',
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final waiting = _waiting;
    final muted = theme.textTheme.bodyLarge?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return TestId.container(
      'wants-screen',
      child: Scaffold(
        appBar: AppBar(title: AppBarTitle(l10n.waitTitle)),
        body: waiting == null
            ? const SizedBox.shrink()
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: TestId.container(
                      'wants-intro',
                      child: WholeWordsText(l10n.waitIntro, style: muted),
                    ),
                  ),
                  if (_counts)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: TestId.container(
                        'wants-challenge',
                        child: WholeWordsText(
                          l10n.chWaitListLine,
                          style: muted,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TestId(
                        'wants-add',
                        button: true,
                        child: FilledButton.icon(
                          onPressed: () => showAddWantSheet(context),
                          icon: const Icon(Icons.add),
                          label: ButtonLabel(l10n.waitAdd),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (waiting.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: TestId.container(
                        'wants-empty',
                        child: WholeWordsText(l10n.waitEmpty, style: muted),
                      ),
                    )
                  else
                    for (final w in waiting)
                      _WantRow(
                        want: w,
                        onTap: () => askAboutWant(context, w),
                        onRemove: () => _remove(w),
                      ),
                ],
              ),
      ),
    );
  }
}

/// A waiting want: its name, its amount if given, and when Home asks.
class _WantRow extends StatelessWidget {
  const _WantRow({
    required this.want,
    required this.onTap,
    required this.onRemove,
  });

  final Want want;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final services = context.services;
    final session = context.session;
    final asks = wantAsksText(
      l10n,
      session.dateLocale,
      want,
      today: services.localDay.todayWire,
    );
    final amount = want.amountMinor;
    // The id on a container, not a merge: the row stays one button (its
    // name, amount and when it asks; a tap answers it; ListTile marks it a
    // button itself, and a second button flag would split the node) and the
    // ⋮ menu keeps a node of its own, so a screen reader reaches Remove.
    return TestId.container(
      'want-row-${want.id}',
      child: FocusRing(builder: (_, focus) => ListTile(
        focusNode: focus,
        title: WholeWordsText(want.name),
        subtitle: WholeWordsText(
          [
            if (amount != null)
              formatMoney(amount, want.currency, session.device.localeName),
            asks,
          ].join(' · '),
        ),
        onTap: onTap,
        trailing: TestId(
          'want-row-menu-${want.id}',
          button: true,
          child: PopupMenuButton<String>(
            tooltip: l10n.waitRemove,
            onSelected: (_) => onRemove(),
            itemBuilder: (_) => [
              appMenuItem(
                value: 'remove',
                child: TestId(
                  'want-remove-${want.id}',
                  child: Text(l10n.waitRemove),
                ),
              ),
            ],
          ),
        ),
      )),
    );
  }
}

/// When Home asks about [want]: today (it's due), tomorrow, or on its day.
String wantAsksText(
  AppLocalizations l10n,
  String dateLocale,
  Want want, {
  required String today,
}) {
  if (want.dueBy(today)) return l10n.waitAsksToday;
  final day = parseWireDate(today)!;
  if (want.dueOn == wireDate(DateTime(day.year, day.month, day.day + 1))) {
    return l10n.waitAsksTomorrow;
  }
  return l10n.waitAsksOn(AppDates.dayShort(dateLocale, parseWireDate(want.dueOn)!));
}

/// A tap on a waiting want: the same question Home asks when it's due, in a
/// dialog, so it can be answered early.
Future<void> askAboutWant(BuildContext context, Want want) async {
  final answer = await showAppDialog<_Answer>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      content: TestId.container(
        'want-dialog',
        child: WantQuestion(
          want: want,
          today: context.services.localDay.todayWire,
          onLetGo: () => Navigator.of(context).pop(_Answer.letGo),
          onYes: () => Navigator.of(context).pop(_Answer.yes),
          onLater: () => Navigator.of(context).pop(_Answer.later),
          idPrefix: 'want-dialog',
        ),
      ),
    ),
  );
  if (answer == null || !context.mounted) return;
  switch (answer) {
    case _Answer.letGo:
      await letWantGo(context, want);
    case _Answer.yes:
      await addWantNow(context, want);
    case _Answer.later:
      await askWantTomorrow(context, want);
  }
}

enum _Answer { letGo, yes, later }

/// A want's question (Home's card, and the list's dialog): its name, "Still
/// want it?", how long it has waited; "Let it go" and "Yes, add it" at the
/// same weight, neither filled; "Ask me tomorrow" quietly under them.
class WantQuestion extends StatelessWidget {
  const WantQuestion({
    super.key,
    required this.want,
    required this.today,
    required this.onLetGo,
    required this.onYes,
    required this.onLater,
    this.idPrefix = 'home-want',
    this.leading,
  });

  final Want want;

  /// The phone's day, as a wire date.
  final String today;
  final VoidCallback onLetGo;
  final VoidCallback onYes;
  final VoidCallback onLater;

  /// The ids' prefix: Home's card and the dialog each have their own.
  final String idPrefix;

  /// A link on the same row as "Ask me tomorrow", at its start (Home's
  /// "1 more waiting").
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final added = parseWireDate(want.addedOn)!;
    final now = parseWireDate(today)!;
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(added.year, added.month, added.day))
        .inDays;
    final later = TestId(
      '$idPrefix-later',
      button: true,
      child: TextButton(
        onPressed: onLater,
        child: ButtonLabel(l10n.waitLater),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TestId(
          '$idPrefix-name',
          child: Semantics(
            header: true,
            child: WholeWordsText(want.name, style: theme.textTheme.titleMedium),
          ),
        ),
        const SizedBox(height: 4),
        WholeWordsText(l10n.waitQuestion, style: theme.textTheme.bodyLarge),
        if (days >= 1) ...[
          const SizedBox(height: 4),
          WholeWordsText(l10n.waitAddedAgo(days), style: muted),
        ],
        const SizedBox(height: 12),
        // The same weight, so the same order side by side and stacked.
        ButtonRow(
          stackInOrder: true,
          children: [
            TestId(
              '$idPrefix-let-go',
              button: true,
              child: OutlinedButton(
                onPressed: onLetGo,
                child: ButtonLabel(l10n.waitLetGo),
              ),
            ),
            TestId(
              '$idPrefix-yes',
              button: true,
              child: OutlinedButton(
                onPressed: onYes,
                child: ButtonLabel(l10n.waitYes),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // One row: the link at the start, "Ask me tomorrow" at the end; one
        // under the other only when they don't fit.
        if (leading case final link?)
          // The card's full width, so "Ask me tomorrow" sits at its end.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [link, later],
            ),
          )
        else
          Align(alignment: AlignmentDirectional.centerEnd, child: later),
      ],
    );
  }
}

/// "Yes, add it": Add opens on Spent with the want's amount and its name as
/// the note; a saved spend answers the want. Add closed unsaved leaves it
/// waiting.
Future<void> addWantNow(BuildContext context, Want want) async {
  final services = context.services;
  final today = services.localDay.todayWire;
  await showEntrySheet(
    context,
    prefill: EntryPrefill(
      amountMinor: want.amountMinor,
      currency: want.currency,
      note: want.name,
    ),
    onAdded: (entry) async {
      await services.journal.wantAdded(
        want.id,
        entryId: entry.id,
        today: today,
      );
    },
  );
}

/// "Let it go": answered, and a snack bar says so, with the amount not
/// spent when it has one. Nothing judges either answer.
Future<void> letWantGo(BuildContext context, Want want) async {
  final services = context.services;
  final l10n = AppLocalizations.of(context);
  final locale = context.readSession.device.localeName;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final done = await services.journal.letWantGo(
    want.id,
    today: services.localDay.todayWire,
  );
  if (!done || messenger == null || !messenger.mounted) return;
  final amount = want.amountMinor;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          amount == null
              ? l10n.waitLetGoneSnackPlain
              : l10n.waitLetGoneSnack(
                  formatMoney(amount, want.currency, locale),
                ),
        ),
      ),
    );
}

/// "Ask me tomorrow": it asks again tomorrow; nothing is counted or said.
Future<void> askWantTomorrow(BuildContext context, Want want) {
  final services = context.services;
  return services.journal.askWantTomorrow(
    want.id,
    today: services.localDay.todayWire,
  );
}

/// The name's count shows over its last this many characters.
const wantCountFrom = 10;

/// "Add something": what it is, about how much (optional), and how long to
/// wait (a day, the default, or a week).
Future<void> showAddWantSheet(BuildContext context) =>
    showAppSheet<void>(
      context: context,
      builder: (_) => const _AddWantSheet(),
    );

class _AddWantSheet extends StatefulWidget {
  const _AddWantSheet();

  @override
  State<_AddWantSheet> createState() => _AddWantSheetState();
}

class _AddWantSheetState extends State<_AddWantSheet> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  int _wait = 1;
  String? _currency;
  bool _tried = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final currency = await context.services.journal.currency() ?? 'USD';
      if (mounted) setState(() => _currency = currency);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  bool get _named => Want.validName(_name.text);

  /// The amount typed, or null when left empty.
  ParsedAmount? get _parsed {
    final currency = _currency;
    if (currency == null || _amount.text.trim().isEmpty) return null;
    return parseAmount(_amount.text, currency);
  }

  String? _amountError(AppLocalizations l10n) =>
      switch (_parsed?.problem) {
        null || AmountProblem.empty => null,
        AmountProblem.tooBig => l10n.addAmountTooBig,
        AmountProblem.invalid || AmountProblem.zero =>
          _tried ? l10n.addAmountError : null,
      };

  Future<void> _save() async {
    setState(() => _tried = true);
    final currency = _currency;
    final parsed = _parsed;
    if (!_named || currency == null || parsed?.problem != null || _busy) {
      return;
    }
    setState(() => _busy = true);
    final services = context.services;
    final navigator = Navigator.of(context);
    try {
      await services.journal.addWant(
        name: _name.text,
        amountMinor: parsed?.minor,
        currency: currency,
        waitDays: _wait,
        today: services.localDay.todayWire,
      );
      navigator.pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final currency = _currency;
    return TestId.container(
      'want-sheet',
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: WholeWordsText(
                    l10n.waitAdd,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 16),
                TestId.container(
                  'want-name',
                  child: LabeledField(
                    label: l10n.waitName,
                    // The example under the field, wrapping freely, so the
                    // field stays one line; read with it by TalkBack.
                    decoration: InputDecoration(
                      helperText: l10n.waitNameHint,
                      helperMaxLines: 4,
                    ),
                    field: (decoration) => TextField(
                      // Asks the keyboard not to learn from what is typed here (Android).
                      enableIMEPersonalizedLearning: false,
                      controller: _name,
                      autofocus: true,
                      textCapitalization: TextCapitalization.sentences,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.next,
                      inputFormatters: const [LineBreaksAsSpaces()],
                      maxLength: Want.nameMax,
                      // The count only over the last 10 characters: until
                      // then the example under the field has its full
                      // width. The limit holds either way, and TalkBack
                      // still hears it (the field's own max length).
                      buildCounter: (
                        context, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) => maxLength != null &&
                              currentLength >= maxLength - wantCountFrom
                          ? Text('$currentLength/$maxLength')
                          : null,
                      style: context.inputText,
                      onChanged: (_) => setState(() {}),
                      decoration: decoration,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TestId.container(
                  'want-amount',
                  child: LabeledField(
                    label: l10n.waitAmount,
                    // Always floating: the label sits small above the
                    // input, so an empty field keeps no band under a
                    // wrapped full-size label.
                    decoration: InputDecoration(
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      errorText: _amountError(l10n),
                      errorMaxLines: 3,
                    ),
                    field: (decoration) => TextField(
                      // Asks the keyboard not to learn from what is typed here (Android).
                      enableIMEPersonalizedLearning: false,
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        if (currency != null)
                          AmountInputFormatter(minorDigitsOf(currency)),
                      ],
                      style: context.inputText,
                      onChanged: (_) => setState(() {}),
                      decoration: decoration,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Semantics(
                  header: true,
                  child: WholeWordsText(
                    l10n.waitFor,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                RadioGroup<int>(
                  groupValue: _wait,
                  onChanged: (days) {
                    if (days != null) setState(() => _wait = days);
                  },
                  child: Column(
                    children: [
                      for (final (days, label) in [
                        (1, l10n.waitOneDay),
                        (7, l10n.waitSevenDays),
                      ])
                        TestId(
                          'want-wait-$days',
                          child: RadioListTile<int>(
                            contentPadding: EdgeInsets.zero,
                            value: days,
                            title: WholeWordsText(label),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                ButtonRow(
                  children: [
                    TestId(
                      'want-cancel',
                      button: true,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: ButtonLabel(l10n.cancel),
                      ),
                    ),
                    TestId(
                      'want-save',
                      button: true,
                      child: FilledButton(
                        onPressed: _named && currency != null && !_busy
                            ? _save
                            : null,
                        child: ButtonLabel(l10n.save),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
