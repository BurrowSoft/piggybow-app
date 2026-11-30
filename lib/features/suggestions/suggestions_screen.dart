import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_dates.dart';
import '../../core/button_label.dart';
import '../../core/clock.dart';
import '../../core/fit_text.dart';
import '../../core/labeled_field.dart';
import '../../core/semantics_id.dart';
import '../../core/services.dart';
import '../../core/snack_message.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../session/session_scope.dart';
import '../../suggestions/suggestion.dart';
import '../../suggestions/suggestions.dart';
import '../../theme/theme.dart';

/// The helpline directory "Get help" opens, in the browser.
const helplineDirectoryUrl = 'https://findahelpline.com';

/// How long "Deleted." offers Undo after ⋮ → Delete.
const suggestionUndoFor = Duration(seconds: 5);

/// What shows under the box after a send.
String sendOutcomeText(AppLocalizations l10n, SendOutcome outcome) => switch (outcome) {
  SendOutcome.sent => l10n.suggestThanks,
  SendOutcome.used => l10n.suggestUsed,
  SendOutcome.cap => l10n.suggestCap,
  SendOutcome.off => l10n.suggestOff,
  SendOutcome.offline => l10n.suggestOffline,
  SendOutcome.failed => l10n.errGeneric,
};

/// Me → Plus → "Your suggestions": a box to send one to the team, the line
/// that this isn't for urgent help with its Get help link, and the person's
/// suggestions, newest first, each with the team's reply under it. Opening
/// it clears Me's dot. The box's text is kept on the phone until it's sent.
/// What a restored backup brought shows read-only.
class SuggestionsScreen extends StatefulWidget {
  const SuggestionsScreen({super.key});

  @override
  State<SuggestionsScreen> createState() => _SuggestionsScreenState();
}

class _SuggestionsScreenState extends State<SuggestionsScreen> {
  final _box = TextEditingController();
  bool _drafted = false;
  bool _sending = false;
  SendOutcome? _outcome;

  /// Deleted on the screen, Undo still offered: deleted on the server only
  /// once its snack bar closes without Undo, or this screen goes.
  final _undoable = <String>{};
  Suggestions? _suggestions;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _suggestions = context.services.suggestions;
      unawaited(_suggestions?.opened());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_drafted) return;
    _drafted = true;
    // The text kept from before: left on this screen, or the app closed.
    _box.text = context.readSession.prefs.suggestionDraft ?? '';
  }

  @override
  void dispose() {
    // Left with Undo still offered: Undo goes with the screen, so the
    // delete is for good.
    for (final id in _undoable) {
      unawaited(_suggestions?.delete(id));
    }
    _undoable.clear();
    _box.dispose();
    super.dispose();
  }

  /// ⋮ → Delete: off the screen at once, nothing asked; "Deleted." with Undo
  /// for [suggestionUndoFor] (with TalkBack or VoiceOver on, until it's used
  /// or closed). Undo puts it back and sends nothing; once the snack bar
  /// closes without it (its time up, swiped away, or replaced by the next
  /// message), the delete is sent, or queued with no connection.
  Future<void> _delete(Suggestion item) async {
    final suggestions = context.services.suggestions;
    if (suggestions == null) return;
    _suggestions ??= suggestions;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final persist = MediaQuery.accessibleNavigationOf(context);
    final hidden = await suggestions.hide(item.id);
    if (hidden == null) return;
    if (!mounted || messenger == null || !messenger.mounted) {
      await suggestions.delete(item.id);
      return;
    }
    _undoable.add(item.id);
    messenger.hideCurrentSnackBar();
    final controller = messenger.showSnackBar(
      SnackBar(
        duration: suggestionUndoFor,
        persist: persist,
        content: SnackMessage(
          lines: [l10n.entryDeleted],
          action: l10n.undo,
          actionId: 'suggest-undo',
          closeAfter: suggestionUndoFor,
          onAction: () {
            if (_undoable.remove(item.id)) unawaited(suggestions.putBack(hidden));
          },
        ),
      ),
    );
    unawaited(
      controller.closed.then((_) {
        if (_undoable.remove(item.id)) unawaited(suggestions.delete(item.id));
      }),
    );
  }

  void _changed(String text) {
    unawaited(context.readSession.prefs.setSuggestionDraft(text));
    setState(() => _outcome = null);
  }

  Future<void> _send() async {
    final suggestions = context.services.suggestions;
    if (suggestions == null || _sending) return;
    final prefs = context.readSession.prefs;
    final lang = Localizations.localeOf(context).languageCode;
    final text = _box.text;
    setState(() {
      _sending = true;
      _outcome = null;
    });
    final outcome = await suggestions.send(text, lang: lang);
    // Only a sent text leaves the phone's draft.
    await prefs.setSuggestionDraft(outcome == SendOutcome.sent ? null : text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _outcome = outcome;
      if (outcome == SendOutcome.sent) _box.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final suggestions = context.services.suggestions;
    final outcome = _outcome;
    final canSend =
        suggestions != null && !_sending && Suggestion.sendable(_box.text) != null;
    final muted = theme.colorScheme.onSurfaceVariant;
    return TestId.container(
      'suggest-screen',
      child: Scaffold(
        appBar: AppBar(title: AppBarTitle(l10n.suggestTitle)),
        body: ListenableBuilder(
          listenable: Listenable.merge([suggestions?.items, suggestions?.kept]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text(
                l10n.suggestIntro,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 16),
              // The label is never cut: above the box when it can't
              // float whole (large text, a long language).
              LabeledField(
                label: l10n.suggestBoxLabel,
                decoration: const InputDecoration(
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
                field: (decoration) => TestId(
                'suggest-box',
                child: TextField(
                  controller: _box,
                  // Asks the keyboard not to learn from what is typed here
                  // (Android).
                  enableIMEPersonalizedLearning: false,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 3,
                  maxLines: 8,
                  maxLength: Suggestion.maxBody,
                  style: context.inputText,
                  onChanged: _changed,
                  decoration: decoration,
                ),
              ),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    l10n.suggestUrgent,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  TestId(
                    'suggest-get-help',
                    button: true,
                    child: TextButton(
                      // In line with the words above it: no side padding;
                      // the button keeps its 48 dp target.
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        alignment: AlignmentDirectional.centerStart,
                      ),
                      onPressed: () => launchUrl(
                        Uri.parse(helplineDirectoryUrl),
                        mode: LaunchMode.externalApplication,
                      ),
                      child: Text(l10n.suggestGetHelp),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TestId(
                  'suggest-send',
                  button: true,
                  child: FilledButton(
                    onPressed: canSend ? _send : null,
                    child: ButtonLabel(l10n.suggestSend),
                  ),
                ),
              ),
              if (outcome != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TestId.container(
                    'suggest-message',
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        sendOutcomeText(l10n, outcome),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              for (final item in suggestions?.items.value ?? const <Suggestion>[])
                _SuggestionCard(
                  item: item,
                  onDelete: () => unawaited(_delete(item)),
                ),
              // From a restored backup: read only, and said so once above
              // them.
              if (suggestions?.kept.value case final kept? when kept.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: TestId.container(
                    'suggest-restored-note',
                    child: Text(
                      l10n.suggestRestoredNote,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ),
                for (final item in kept) _SuggestionCard(item: item),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One suggestion: its date, its text, and "Sent" or the team's reply with
/// its date; ⋮ → Delete when it can be deleted.
class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({required this.item, this.onDelete});

  final Suggestion item;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final ink = theme.colorScheme.onSurface;
    final dateLocale = context.session.dateLocale;
    final zone = context.services.localDay.zone;
    String date(DateTime at) =>
        AppDates.longDate(dateLocale, Clock.localDateOf(at, zone));
    final reply = item.reply;
    final repliedAt = item.repliedAt;
    final onDelete = this.onDelete;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TestId.container(
        'suggest-item-${item.id}',
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              16,
              onDelete == null ? 12 : 0,
              onDelete == null ? 16 : 0,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: WholeWordsText(
                        date(item.createdAt),
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                    if (onDelete != null)
                      TestId(
                        'suggest-menu-${item.id}',
                        button: true,
                        child: PopupMenuButton<void>(
                          itemBuilder: (_) => [
                            PopupMenuItem<void>(
                              onTap: onDelete,
                              child: TestId(
                                'suggest-delete',
                                button: true,
                                child: Text(l10n.suggestDelete),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: EdgeInsetsDirectional.only(end: onDelete == null ? 0 : 16),
                  child: Text(
                    item.body,
                    style: theme.textTheme.bodyLarge?.copyWith(color: ink),
                  ),
                ),
                const SizedBox(height: 8),
                if (reply == null)
                  Text(
                    l10n.suggestSent,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  )
                else
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: onDelete == null ? 0 : 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        WholeWordsText(
                          l10n.suggestFromTeam,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        // Plain text: never a link, never markdown.
                        Text(
                          reply,
                          style: theme.textTheme.bodyLarge?.copyWith(color: ink),
                        ),
                        if (repliedAt != null) ...[
                          const SizedBox(height: 4),
                          WholeWordsText(
                            date(repliedAt),
                            style: theme.textTheme.bodySmall?.copyWith(color: muted),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
