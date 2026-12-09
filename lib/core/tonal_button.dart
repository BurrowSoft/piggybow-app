import 'package:flutter/material.dart';

/// A tonal filled button: quieter than the screen's main action. The app
/// theme's filled-button style gives every FilledButton, `.tonal` too, the
/// accent fill, so a plain `FilledButton.tonal` here would look like the
/// main action. This one keeps the tonal colours and everything else from
/// the theme (shape, size, focus ring).
class TonalButton extends StatelessWidget {
  const TonalButton({super.key, required this.onPressed, required this.child});

  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FilledButton.tonal(
      style: FilledButton.styleFrom(
        backgroundColor: colors.secondaryContainer,
        foregroundColor: colors.onSecondaryContainer,
      ),
      onPressed: onPressed,
      child: child,
    );
  }
}
