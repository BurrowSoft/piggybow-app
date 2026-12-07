import 'package:flutter/material.dart';

import '../../core/fit_text.dart';
import '../../core/focus_ring.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../journal/category.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/money.dart';
import '../../session/session_scope.dart';
import '../../theme/theme.dart';

/// Me → Money → Category plans (feature 37): an optional monthly amount for
/// any category the Add sheet offers, in its order. A tap opens the plan
/// dialog: Save, Cancel, and Remove plan when one is set (at once, with no
/// confirm). Summary's current month shows them. Free for everyone.
class CategoryPlansScreen extends StatefulWidget {
  const CategoryPlansScreen({super.key});

  @override
  State<CategoryPlansScreen> createState() => _CategoryPlansScreenState();
}

class _CategoryPlansScreenState extends State<CategoryPlansScreen> {
  AppServices? _services;
  Map<String, int>? _plans;
  Set<SpendCategory> _hidden = const {};
  List<CustomCategory> _customs = const [];
  String _currency = 'USD';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final services = _services = context.services;
      services.journal.addListener(_load);
      services.plus?.addListener(_load);
      _load();
    });
  }

  @override
  void dispose() {
    _services?.journal.removeListener(_load);
    _services?.plus?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final store = _services?.journal;
    if (store == null) return;
    final plans = await store.categoryPlans();
    final hidden = await store.hiddenBuiltIns();
    final customs = await store.customCategories();
    final currency = await store.currency() ?? 'USD';
    if (!mounted) return;
    setState(() {
      _plans = plans;
      _hidden = hidden;
      _customs = customs;
      _currency = currency;
    });
  }

  Future<void> _edit(String id, String name) async {
    final store = context.services.journal;
    final result = await showDialog<({int? minor})>(
      context: context,
      builder: (_) => _CategoryPlanDialog(
        category: name,
        plan: _plans?[id],
        currency: _currency,
        locale: context.session.device.localeName,
      ),
    );
    if (result == null) return;
    final minor = result.minor;
    if (minor == null) {
      await store.removeCategoryPlan(id);
    } else {
      await store.setCategoryPlan(id, minor);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final plans = _plans;
    final locale = context.session.device.localeName;
    final customs = {for (final c in _customs) c.id: c};
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return TestId.container(
      'category-plans-screen',
      child: Scaffold(
        appBar: AppBar(title: AppBarTitle(l10n.catPlansTitle)),
        body: plans == null
            ? const SizedBox.shrink()
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: TestId.container(
                      'category-plans-intro',
                      child: WholeWordsText(l10n.catPlansIntro, style: muted),
                    ),
                  ),
                  for (final id in usableCategories(
                    hidden: _hidden,
                    customs: _customs,
                    plus: _services?.plus?.active ?? false,
                  ))
                    TestId(
                      'category-plan-$id',
                      button: true,
                      child: FocusRing(builder: (_, focus) => ListTile(
                        focusNode: focus,
                        leading: Icon(categoryIcon(id, customs)),
                        title: WholeWordsText(categoryName(l10n, id, customs)),
                        subtitle: WholeWordsText(
                          switch (plans[id]) {
                            final plan? => formatMoney(plan, _currency, locale),
                            null => l10n.catPlansNone,
                          },
                        ),
                        onTap: () => _edit(id, categoryName(l10n, id, customs)),
                      )),
                    ),
                ],
              ),
      ),
    );
  }
}

/// A category's monthly plan (feature 37), as the weekly plan's dialog: the
/// amount in the home currency, Save, Cancel, and Remove plan when one is
/// set. Pops (minor: the amount) for Save, (minor: null) for Remove, and
/// nothing for Cancel.
class _CategoryPlanDialog extends StatefulWidget {
  const _CategoryPlanDialog({
    required this.category,
    required this.plan,
    required this.currency,
    required this.locale,
  });

  final String category;
  final int? plan;
  final String currency;
  final String locale;

  @override
  State<_CategoryPlanDialog> createState() => _CategoryPlanDialogState();
}

class _CategoryPlanDialogState extends State<_CategoryPlanDialog> {
  late final _amount = TextEditingController(
    text: widget.plan == null
        ? ''
        : inputAmount(widget.plan!, widget.currency, widget.locale),
  );
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    final parsed = parseAmount(_amount.text, widget.currency);
    if (parsed.problem != null) {
      setState(
        () => _error = parsed.problem == AmountProblem.tooBig
            ? l10n.addAmountTooBig
            : amountZeroOrLess(_amount.text, widget.currency)
            ? l10n.planAboveZero
            : l10n.catPlanNeeded,
      );
      return;
    }
    Navigator.of(context).pop((minor: parsed.minor!));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: WholeWordsText(
        l10n.catPlanDialogTitle(widget.category),
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      content: TestId(
        'category-plan-amount',
        child: TextField(
          // Asks the keyboard not to learn from what is typed here (Android).
          enableIMEPersonalizedLearning: false,
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: context.inputText,
          onChanged: (_) => setState(() => _error = null),
          decoration: InputDecoration(
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(l10n.catPlanField),
            ),
            errorText: _error,
            errorMaxLines: 3,
          ),
        ),
      ),
      actions: [
        TestId(
          'category-plan-cancel',
          button: true,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
        ),
        if (widget.plan != null)
          TestId(
            'category-plan-remove',
            button: true,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop((minor: null)),
              child: Text(l10n.mePlanRemove),
            ),
          ),
        TestId(
          'category-plan-save',
          button: true,
          child: TextButton(onPressed: _save, child: Text(l10n.save)),
        ),
      ],
    );
  }
}
