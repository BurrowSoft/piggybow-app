import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../reminder_rules/reminder_rules.dart';
import '../../theme/theme.dart' show PiggybowColors;
import 'reminder_plan.dart';

/// The words on the notification: copy keys only, never anything the person
/// wrote (lock screens are public).
class ReminderCopy {
  ReminderCopy({
    required this.title,
    required this.bodies,
    required this.channelName,
    required this.channelDescription,
    this.addSpend,
  }) : assert(bodies.length == reminderBodyCount);

  final String title;

  /// notifBody1 to notifBody3: a day's reminder uses
  /// bodies[reminderBody(day) - 1], so the words change from day to day.
  final List<String> bodies;

  /// The Android notification channel's name and description (Settings →
  /// Notifications).
  final String channelName;
  final String channelDescription;

  /// The reminder's one action, "Add a spend": the Add sheet on Spent, as
  /// the home-screen shortcut opens it. Null: no action.
  final String? addSpend;

  /// The body of the reminder that fires on [day] (its local date).
  String bodyFor(DateTime day) => bodies[reminderBody(day) - 1];
}

/// Local notifications for the daily reminder (a fake in widget tests).
abstract interface class ReminderScheduler {
  /// Replaces every scheduled reminder with [plan].
  Future<void> replaceAll(List<PlannedReminder> plan, ReminderCopy copy);

  /// Cancels every daily reminder, scheduled or already shown.
  Future<void> cancelAll();

  /// A reminder tapped (a start from one included) and not yet answered:
  /// the Add sheet opens once for it (plan §3.10). Its "Add a spend" action
  /// isn't a tap: it goes the shortcut's way (PlatformReminderScheduler's
  /// onAddSpend).
  ValueListenable<bool> get tapPending;

  /// Answers the pending tap: true once, then false until another one, so
  /// a shell built later never replays a tap already answered.
  bool takeTap();

  /// Starts listening for taps, and takes a start from a reminder as one.
  Future<void> listen();
}

/// flutter_local_notifications: inexact alarms that may fire while the
/// phone idles (no exact-alarm permission). The plugin's boot receiver
/// re-schedules them after a restart (RECEIVE_BOOT_COMPLETED).
class PlatformReminderScheduler implements ReminderScheduler {
  PlatformReminderScheduler({
    FlutterLocalNotificationsPlugin? plugin,
    this.onAddSpend,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _ready;
  final _tapPending = ValueNotifier<bool>(false);

  /// The reminder's "Add a spend" tapped, or a start from it: main.dart
  /// hands it to the shortcut's own path (LaunchActions), so it ends the
  /// way the shortcut does.
  final VoidCallback? onAddSpend;

  /// The words of the iOS category's action, as last registered.
  String? _categoryTitle;

  @override
  ValueListenable<bool> get tapPending => _tapPending;

  @override
  bool takeTap() {
    if (!_tapPending.value) return false;
    _tapPending.value = false;
    return true;
  }

  @override
  Future<void> listen() async {
    await _init();
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      _answer(launch!.notificationResponse);
    }
  }

  /// "Add a spend" asks for the Add sheet the shortcut's way; anything else
  /// is a tap on the reminder itself, as before.
  void _answer(NotificationResponse? response) {
    if (response?.actionId == addSpendActionId) {
      onAddSpend?.call();
    } else {
      _tapPending.value = true;
    }
  }

  static const channelId = 'daily_reminder';

  /// The reminder's action, and the iOS category that carries it.
  static const addSpendActionId = 'add_spend';
  static const categoryId = 'daily_reminder';

  /// Every daily reminder, scheduled or already shown.
  Future<void> _cancelDaily() async {
    final ids = {
      for (final p in await _plugin.pendingNotificationRequests()) p.id,
      for (final a in await _plugin.getActiveNotifications())
        if (a.id != null) a.id!,
    };
    for (final id in ids) {
      await _plugin.cancel(id: id);
    }
  }

  Future<void> _init() => _ready ??= _initialize(null);

  /// Starts the plugin; on iOS with the category for [addSpend], if given.
  Future<void> _initialize(String? addSpend) => _plugin
      .initialize(
        settings: InitializationSettings(
          android: const AndroidInitializationSettings('ic_notification'),
          // Permission is asked when the reminder is turned on, never by
          // merely starting the plugin.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
            notificationCategories: [
              if (addSpend != null) _category(addSpend),
            ],
          ),
        ),
        onDidReceiveNotificationResponse: _answer,
      )
      .then((_) {});

  /// iOS draws a notification's actions from its category, and only the
  /// plugin's initialize registers categories: it runs again when the
  /// action's words change (the app's language). Android's actions travel
  /// with each notification, so there it never runs again.
  Future<void> _registerCategory(String? addSpend) async {
    if (addSpend == null || addSpend == _categoryTitle) return;
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios == null) return;
    await _initialize(addSpend);
    _categoryTitle = addSpend;
  }

  /// "Add a spend" as an iOS action: in the foreground, so the app opens.
  static DarwinNotificationCategory _category(String addSpend) =>
      DarwinNotificationCategory(
        categoryId,
        actions: [
          DarwinNotificationAction.plain(
            addSpendActionId,
            addSpend,
            options: {DarwinNotificationActionOption.foreground},
          ),
        ],
      );

  /// The plugin only makes a channel the first time one of its notifications
  /// shows, so the phone's settings wouldn't list it until then. Made as soon
  /// as the reminder is on, with the same name and default importance its
  /// notifications use, so it can be muted or changed beforehand. Making an
  /// existing channel again only renames it (the app language), never resets
  /// what the person chose.
  Future<void> _ensureChannel(String id, ReminderCopy copy) async {
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          AndroidNotificationChannel(
            id,
            copy.channelName,
            description: copy.channelDescription,
          ),
        );
  }

  NotificationDetails _dailyDetails(ReminderCopy copy) => NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      copy.channelName,
      channelDescription: copy.channelDescription,
      icon: 'ic_notification',
      // The shade tints the small icon and the app name with it: the app's berry.
      color: PiggybowColors.deepRose,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
      // "Add a spend": the app opens (the shortcut's way), and the
      // reminder goes from the shade.
      actions: copy.addSpend == null
          ? null
          : [
              AndroidNotificationAction(
                addSpendActionId,
                copy.addSpend!,
                showsUserInterface: true,
                cancelNotification: true,
              ),
            ],
    ),
    iOS: DarwinNotificationDetails(
      categoryIdentifier: copy.addSpend == null ? null : categoryId,
    ),
  );

  @override
  Future<void> replaceAll(List<PlannedReminder> plan, ReminderCopy copy) async {
    await _init();
    await _registerCategory(copy.addSpend);
    await _cancelDaily();
    if (plan.isNotEmpty) await _ensureChannel(channelId, copy);
    final details = _dailyDetails(copy);
    for (final r in plan) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: copy.title,
        body: copy.bodyFor(r.at),
        scheduledDate: r.at,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  @override
  Future<void> cancelAll() async {
    await _init();
    await _cancelDaily();
  }
}
