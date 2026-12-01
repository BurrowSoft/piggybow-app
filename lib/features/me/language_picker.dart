import 'package:flutter/material.dart';

import '../../core/app_dialog.dart';
import '../../core/fit_text.dart';
import '../../core/semantics_id.dart';
import '../../l10n/gen/app_localizations.dart';

/// Me → Language (feature 33): the phone's language, the default, or one of
/// the languages this build ships, each in its own name.

/// Each language's own name, never translated: someone who can't read the
/// language the app is in still finds theirs. In the picker's order; Thai
/// and Italian show only in a build that offers them.
const languageNames = {
  'en': 'English',
  'de': 'Deutsch',
  'es': 'Español',
  'fr': 'Français',
  'pt': 'Português (Brasil)',
  'th': 'ไทย',
  'it': 'Italiano',
};

/// The picker's choices: the phone's language (null) first, then each of
/// [shipped] in [languageNames]' order.
List<String?> pickerLanguages(List<String> shipped) => [
  null,
  for (final code in languageNames.keys)
    if (shipped.contains(code)) code,
];

/// Me → Language's subtitle: the chosen language's own name, else "Phone's
/// language".
String languageRowSubtitle(AppLocalizations l10n, String? chosen) =>
    chosen == null ? l10n.meLanguagePhone : languageNames[chosen]!;

/// The id of a choice's row in the picker.
String languageRowId(String? code) => 'language-${code ?? 'phone'}';

/// The picker, with [chosen] selected (null: the phone's). Returns the
/// tapped choice (a record, so the phone's, null, isn't a dismissal), or
/// null when dismissed.
Future<({String? code})?> pickLanguage(
  BuildContext context, {
  required String? chosen,
  required List<String> shipped,
}) => showAppSheet<({String? code})>(
  context: context,
  builder: (context) =>
      _LanguageSheet(chosen: chosen, choices: pickerLanguages(shipped)),
);

class _LanguageSheet extends StatelessWidget {
  const _LanguageSheet({required this.chosen, required this.choices});

  final String? chosen;
  final List<String?> choices;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return TestId.container(
      'language-sheet',
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
                child: Text(l10n.meLanguage, style: theme.textTheme.titleLarge),
              ),
              // An index, not the code: the phone's is null, which a radio
              // group reads as "nothing selected".
              RadioGroup<int>(
                groupValue: choices.indexOf(chosen),
                onChanged: (i) {
                  if (i != null) {
                    Navigator.of(context).pop((code: choices[i]));
                  }
                },
                child: Column(
                  children: [
                    for (final (i, code) in choices.indexed)
                      TestId(
                        languageRowId(code),
                        child: RadioListTile<int>(
                          value: i,
                          title: code == null
                              // Whole at any size: "Gerätesprache" is one
                              // long word at 320 dp, text ×2.
                              ? WholeWordsText(l10n.meLanguagePhone)
                              // Spoken in its own language, as it's written.
                              : Text.rich(
                                  TextSpan(
                                    text: languageNames[code],
                                    locale: Locale(code),
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
