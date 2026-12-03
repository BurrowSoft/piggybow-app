import 'package:flutter/widgets.dart';

import '../challenges/challenges.dart' show ChallengeKind;

import '../features/app_icon/app_icon.dart' show AppIconPlatform;
import '../features/plus/plus_entitlement.dart';
import '../features/rating/rating_prompt.dart';
import '../features/reminder/reminder_scheduler.dart';
import '../features/widget/widget_sync.dart'
    show ChannelWidgetBridge, WidgetBridge;
import '../journal/entry_draft.dart';
import '../journal/journal_store.dart';
import '../journal/receipt_picker.dart';
import '../pig/milestones.dart' show Milestone;
import '../pig/pig_mood.dart' show PigReaction;
import '../tips/pig_tips.dart';
import 'app_lock.dart';
import 'clock.dart';
import 'device.dart';
import 'launch_actions.dart';
import 'local_day.dart';
import 'staging_tools.dart';

/// The app's dependencies beyond the session (which covers the device
/// account). Only [pigTips] talks to a server, and only once the person
/// turns tips on.
class AppServices {
  AppServices({
    required this.clock,
    required this.localDay,
    required this.journal,
    required this.reminders,
    required this.notifications,
    required this.launchActions,
    required this.rating,
    this.appLock,
    this.plus,
    this.pigTips,
    this.receiptPicker,
    this.widget = const ChannelWidgetBridge(),
    this.appIcons,
    this.stagingTestError = stagingToolsEnabled ? throwStagingTestError : null,
    bool onboarded = true,
  }) : onboarded = ValueNotifier(onboarded);

  final Clock clock;

  /// The home-screen widget's store on the phone: Delete everything clears
  /// it, whatever Plus says (F-WG-1).
  final WidgetBridge widget;

  /// Today on this phone (its live time zone).
  final LocalDay localDay;

  /// The journal: entries, goals and the journal's settings.
  final JournalStore journal;

  /// The daily reminder's notifications (flutter_local_notifications).
  final ReminderScheduler reminders;

  /// Asking for, and reading, the permission to show notifications.
  final NotificationPermission notifications;

  /// The home-screen shortcut, "Add a spend" (Android).
  final LaunchActions launchActions;

  /// The store's own rating prompt, at a happy moment (rating_prompt.dart).
  final RatingPrompt rating;

  /// The app icon's switch (feature 44, app_icon.dart); null where there's
  /// none (most tests, a build without Plus): the icon then never changes.
  final AppIconPlatform? appIcons;

  /// Receipt photos from the system's camera app or photo picker (feature
  /// 43); null where there's none (most tests): the sheet then offers no
  /// photo.
  final ReceiptPicker? receiptPicker;

  /// The entry sheet a photo pick left when Android closed the app, found
  /// at the start (restoreDraft, main.dart): HomeShell opens it again, once.
  final pendingDraft = ValueNotifier<EntryDraft?>(null);

  /// What was just added, for the pig's reaction (plan §4.4): set after an
  /// Add, cleared when the app goes to the background.
  final lastAdd = ValueNotifier<PigReaction?>(null);

  /// Each Add from the Add sheet, as it closes (feature 7): a new value every
  /// time, even for the same reaction twice in a row ([lastAdd] doesn't
  /// change then), so Home hears every one. Never set by an edit, Add again
  /// or a repeat. The sheet sets it before [lastAdd], so Home still sees the
  /// pig as it was just before the Add.
  final justAdded = ValueNotifier<JustAdded?>(null);

  /// The gentle milestone reached in this visit (feature 31): Home's pig is
  /// delighted and says so until the next Add, or until the app goes to the
  /// background (main.dart clears it with [lastAdd]).
  final lastMilestone = ValueNotifier<Milestone?>(null);

  /// A gentle challenge done in this visit (feature 41): Home's pig is
  /// delighted and says so, like a milestone, until the next Add or until
  /// the app goes to the background.
  final lastChallengeDone = ValueNotifier<ChallengeKind?>(null);

  /// Whether onboarding is done (the journal's flag, read at start): the
  /// router shows onboarding until it is, and never after.
  final ValueNotifier<bool> onboarded;

  /// App lock; null when APP_LOCK_ENABLED is off.
  final AppLock? appLock;

  /// Piggybow Plus: whether it's on, and its purchases (decision 79). null
  /// while PLUS_ENABLED is off, and so in every release build (AppConfig):
  /// then no Plus row, paywall or Plus feature shows anywhere.
  final PlusEntitlement? plus;

  /// Pig tips: the switch, the day's written tip and Report. Null where the
  /// build has no tips (AI_TIPS_ENABLED off, or no tips project set); A3's
  /// screens show only when it's set and [PigTips.offered].
  final PigTips? pigTips;

  /// Staging and dev builds only: sends a test error to Sentry (if a DSN is set).
  final void Function()? stagingTestError;
}

/// One Add from the Add sheet (feature 7): the entry it added, and the pig's
/// reaction to it.
class JustAdded {
  JustAdded({required this.entryId, required this.reaction});

  final String entryId;
  final PigReaction reaction;
}

class ServicesScope extends InheritedWidget {
  const ServicesScope({
    super.key,
    required this.services,
    required super.child,
  });

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ServicesScope>()!.services;

  @override
  bool updateShouldNotify(ServicesScope oldWidget) =>
      services != oldWidget.services;
}

extension ServicesContext on BuildContext {
  AppServices get services => ServicesScope.of(this);
}
