import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/app_dialog.dart';
import '../../core/semantics_id.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../theme/theme.dart';
import '../app_icon/app_icon.dart';

/// Me → Your pig → App icon (feature 44): the four pigs, happy (the default,
/// free) first.

/// An icon's name.
String appIconName(AppLocalizations l10n, AppIcon icon) => switch (icon) {
  AppIcon.happy => l10n.appIconHappy,
  AppIcon.calm => l10n.appIconCalm,
  AppIcon.delighted => l10n.appIconDelighted,
  AppIcon.sleepy => l10n.appIconSleepy,
};

/// Me → App icon's subtitle: the icon on; when Plus has ended and a Plus
/// icon is still chosen, that it comes back with Plus.
String appIconRowSubtitle(
  AppLocalizations l10n, {
  required AppIcon? chosen,
  required bool plusActive,
}) => chosen != null && chosen != AppIcon.happy && !plusActive
    ? l10n.meAppIconComesBack(appIconName(l10n, chosen))
    : appIconName(l10n, appliedIcon(chosen, plusActive: plusActive));

/// The id of an icon's row in the picker.
String appIconRowId(AppIcon icon) => 'app-icon-${icon.name}';

/// The picker, with [shown] selected. Returns the tapped icon, or null when
/// dismissed.
Future<AppIcon?> pickAppIcon(BuildContext context, {required AppIcon shown}) =>
    showAppSheet<AppIcon>(
      context: context,
      builder: (context) => _AppIconSheet(shown: shown),
    );

class _AppIconSheet extends StatelessWidget {
  const _AppIconSheet({required this.shown});

  final AppIcon shown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return TestId.container(
      'app-icon-sheet',
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
                child: Text(l10n.meAppIcon, style: theme.textTheme.titleLarge),
              ),
              RadioGroup<AppIcon>(
                groupValue: shown,
                onChanged: (icon) {
                  if (icon != null) Navigator.of(context).pop(icon);
                },
                child: Column(
                  children: [
                    for (final icon in AppIcon.values)
                      TestId(
                        appIconRowId(icon),
                        child: RadioListTile<AppIcon>(
                          value: icon,
                          title: _AppIconTitle(icon: icon),
                        ),
                      ),
                  ],
                ),
              ),
              // Android's launchers take a moment, and some drop the
              // home-screen icon (feature 44's note); iOS says it itself.
              if (defaultTargetPlatform == TargetPlatform.android)
                TestId(
                  'app-icon-android-note',
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: Text(
                      l10n.appIconAndroidNote,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: context.palette.mutedText,
                      ),
                    ),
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

/// An icon's picture (the launcher icon itself), its name, and "Plus" beside
/// a Plus icon. With large text on a narrow phone, "Plus" goes under the
/// name, and the name under the picture when even its longest word can't
/// fit beside it: a word is never broken.
class _AppIconTitle extends StatelessWidget {
  const _AppIconTitle({required this.icon});

  final AppIcon icon;

  static const double _picture = 40;
  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = context.palette;
    final name = appIconName(l10n, icon);
    final picture = ExcludeSemantics(
      child: SvgPicture.asset(
        'assets/app_icon/${icon.name}.svg',
        width: _picture,
        height: _picture,
      ),
    );
    final label = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(name),
        if (icon != AppIcon.happy)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: palette.pillBackground,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              l10n.themePlusLabel,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: palette.accent),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final beside = constraints.maxWidth - _picture - _gap;
        if (_longestWord(context, name) <= beside) {
          return Row(
            children: [
              picture,
              const SizedBox(width: _gap),
              Expanded(child: label),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [picture, const SizedBox(height: 8), label],
        );
      },
    );
  }

  /// How wide [text]'s longest word is, in the title's style and text size.
  static double _longestWord(BuildContext context, String text) {
    var widest = 0.0;
    for (final word in text.split(RegExp(r'\s+'))) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: DefaultTextStyle.of(context).style),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    return widest;
  }
}
