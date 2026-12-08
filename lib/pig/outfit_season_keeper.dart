import 'package:flutter/widgets.dart';

import '../core/services.dart';
import '../session/app_session.dart';
import 'pig_outfit.dart';

/// When the Santa hat's season ends with it on, it quietly goes back to
/// None (feature 46, UX): no message, and it's offered again next
/// December. Checked at start, when the app comes back to the front, and
/// when the phone's day or zone changes.
class OutfitSeasonKeeper extends StatefulWidget {
  const OutfitSeasonKeeper({
    super.key,
    required this.session,
    required this.services,
    required this.child,
  });

  final AppSession session;
  final AppServices services;
  final Widget child;

  @override
  State<OutfitSeasonKeeper> createState() => _OutfitSeasonKeeperState();
}

class _OutfitSeasonKeeperState extends State<OutfitSeasonKeeper>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.services.localDay.addListener(_check);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.services.localDay.removeListener(_check);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  void _check() {
    final chosen = widget.session.chosenOutfit;
    if (chosen == null || !chosen.seasonal) return;
    if (santaSeason(widget.services.localDay.today)) return;
    widget.session.setOutfit(null);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
