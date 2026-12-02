import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/features/reminder/reminder_plan.dart';
import 'package:piggybow/features/reminder/reminder_scheduler.dart';
import 'package:piggybow/theme/theme.dart' show PiggybowColors;
import 'package:timezone/timezone.dart' as tz;

/// PlatformReminderScheduler on the plugin's Android method channel
/// (answered here): replaceAll clears the daily reminders first, then one
/// inexact alarm per planned day with copy only (nothing the person wrote);
/// the plugin is initialised once and never asks for permission by itself.
/// Then the reminder's "Add a spend" (an Android action, an iOS category),
/// and how a tap, or a start from one, is answered.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Clock(); // loads the time-zone data before the plan below is built
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  late List<MethodCall> calls;

  /// What the plugin reports as scheduled / shown (ids).
  var pending = <int>[];
  var active = <int>[];

  /// How the app was started, as the plugin reports it (null: not by a
  /// notification).
  Map<String, Object?>? launch;

  setUp(() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    calls = [];
    pending = [];
    active = [];
    launch = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return switch (call.method) {
            'initialize' => true,
            'getNotificationAppLaunchDetails' => launch,
            'pendingNotificationRequests' => [
              for (final id in pending)
                {'id': id, 'title': null, 'body': null, 'payload': null},
            ],
            'getActiveNotifications' => [
              for (final id in active) {'id': id, 'channelId': null},
            ],
            _ => null,
          };
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  final copy = ReminderCopy(
    title: 'Piggybow',
    bodies: ['One?', 'Two?', 'Three?'],
    channelName: 'Daily reminder',
    channelDescription: 'A gentle evening nudge to note your day.',
  );
  final bangkok = tz.getLocation('Asia/Bangkok');
  final plan = [
    PlannedReminder(1, tz.TZDateTime(bangkok, 2099, 1, 1, 21)),
    PlannedReminder(2, tz.TZDateTime(bangkok, 2099, 1, 2, 21)),
  ];

  List<String> methods() => calls.map((c) => c.method).toList();
  List<int> cancelledIds() => [
    for (final c in calls.where((c) => c.method == 'cancel'))
      (c.arguments as Map)['id'] as int,
  ];

  test('replaceAll: init once, clear the daily ones, then one alarm per '
      'day', () async {
    final s = PlatformReminderScheduler();
    await s.replaceAll(plan, copy);
    await s.replaceAll(plan, copy);

    expect(methods().where((m) => m == 'initialize'), hasLength(1));
    expect(methods(), [
      'initialize',
      'pendingNotificationRequests',
      'getActiveNotifications',
      'createNotificationChannel',
      'zonedSchedule',
      'zonedSchedule',
      'pendingNotificationRequests',
      'getActiveNotifications',
      'createNotificationChannel',
      'zonedSchedule',
      'zonedSchedule',
    ]);

    final scheduled = [
      for (final c in calls.where((call) => call.method == 'zonedSchedule'))
        Map<String, dynamic>.from(c.arguments as Map),
    ];
    final first = scheduled.first;
    expect(first['id'], 1);
    expect(first['title'], 'Piggybow');
    // The body follows the day: 1 January has the first, the 2nd the next.
    expect(first['body'], 'One?');
    expect(scheduled[1]['body'], 'Two?');
    final specifics = first['platformSpecifics'].toString();
    expect(specifics, contains(PlatformReminderScheduler.channelId));
    expect(specifics, contains('inexactAllowWhileIdle'));
    // The shade's accent is the app's berry (#A8456A), not the system's colour.
    final android = Map<String, Object?>.from(first['platformSpecifics'] as Map);
    final accent = [
      for (final k in ['colorAlpha', 'colorRed', 'colorGreen', 'colorBlue']) android[k] as int,
    ].fold(0, (argb, c) => (argb << 8) | c);
    expect(accent, PiggybowColors.deepRose.toARGB32());
    expect(accent, 0xFFA8456A);
  });

  test('cancelAll initialises the plugin first (small icon)', () async {
    await PlatformReminderScheduler().cancelAll();
    final init = calls.firstWhere((c) => c.method == 'initialize');
    expect(init.arguments.toString(), contains('ic_notification'));
    expect(calls.last.method, 'getActiveNotifications');
  });

  test('an empty plan only clears', () async {
    await PlatformReminderScheduler().replaceAll(const [], copy);
    expect(methods(), [
      'initialize',
      'pendingNotificationRequests',
      'getActiveNotifications',
    ]);
  });

  test('cancelAll removes every daily reminder, scheduled or shown', () async {
    pending = [20991231, 20990101];
    active = [20991230, 20991231];
    await PlatformReminderScheduler().cancelAll();
    expect(cancelledIds().toSet(), {20991231, 20990101, 20991230});
    expect(cancelledIds(), hasLength(3), reason: 'each id once');
  });

  ReminderCopy withAction(String addSpend) => ReminderCopy(
    title: 'Piggybow',
    bodies: ['One?', 'Two?', 'Three?'],
    channelName: 'Daily reminder',
    channelDescription: 'A gentle evening nudge to note your day.',
    addSpend: addSpend,
  );
  Map<String, Object?> firstSpecifics() => Map<String, Object?>.from(
    (calls.firstWhere((c) => c.method == 'zonedSchedule').arguments
        as Map)['platformSpecifics'] as Map,
  );
  List<Map<String, Object?>> inits() => [
    for (final c in calls.where((c) => c.method == 'initialize'))
      Map<String, Object?>.from(c.arguments as Map),
  ];

  group('"Add a spend" on the reminder', () {
    test('Android: an action that opens the app and clears the reminder', () async {
      await PlatformReminderScheduler().replaceAll(plan, withAction('Add a spend'));
      final actions = firstSpecifics()['actions'] as List;
      final action = Map<String, Object?>.from(actions.single as Map);
      expect(action['id'], PlatformReminderScheduler.addSpendActionId);
      expect(action['title'], 'Add a spend');
      expect(action['showsUserInterface'], isTrue);
      expect(action['cancelNotification'], isTrue);
      expect(inits(), hasLength(1), reason: 'no category on Android');
    });

    test('without its words: no action, as before', () async {
      await PlatformReminderScheduler().replaceAll(plan, copy);
      expect(firstSpecifics().containsKey('actions'), isFalse);
    });

    test('iPhone: a category with a foreground action, registered when its '
        'words are new, and named by the reminder', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      IOSFlutterLocalNotificationsPlugin.registerWith();
      final s = PlatformReminderScheduler();
      await s.replaceAll(plan, withAction('Add a spend'));
      await s.replaceAll(plan, withAction('Add a spend'));

      // Started without one, then once with it: the same words twice
      // register nothing more.
      expect(inits(), hasLength(2));
      expect(inits().first['notificationCategories'], isEmpty);
      final category = Map<String, Object?>.from(
        (inits().last['notificationCategories'] as List).single as Map,
      );
      expect(category['identifier'], PlatformReminderScheduler.categoryId);
      final action = Map<String, Object?>.from(
        (category['actions'] as List).single as Map,
      );
      expect(action['identifier'], PlatformReminderScheduler.addSpendActionId);
      expect(action['title'], 'Add a spend');
      expect(action['options'], [DarwinNotificationActionOption.foreground.value]);
      // Registering it never asks for permission.
      expect(inits().last['requestAlertPermission'], isFalse);
      expect(
        firstSpecifics()['categoryIdentifier'],
        PlatformReminderScheduler.categoryId,
      );

      // The app's language changed: the category again, in its words.
      await s.replaceAll(plan, withAction('Anotar un gasto'));
      expect(inits(), hasLength(3));
      expect(inits().last.toString(), contains('Anotar un gasto'));
    });
  });

  group('answering the reminder', () {
    /// What the phone hands the plugin: a tap on the reminder itself
    /// ([actionId] null), or on its action.
    Map<String, Object?> response({String? actionId}) => {
      'notificationId': 20990101,
      'actionId': actionId,
      'input': null,
      'payload': null,
      'notificationResponseType': actionId == null ? 0 : 1,
    };
    Future<void> deliver(Map<String, Object?> response) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              channel.codec.encodeMethodCall(
                MethodCall('didReceiveNotificationResponse', response),
              ),
              (_) {},
            );
    const addSpend = PlatformReminderScheduler.addSpendActionId;

    test('"Add a spend" asks for the Add sheet the shortcut\'s way, and is '
        'no plain tap', () async {
      var asked = 0;
      final s = PlatformReminderScheduler(onAddSpend: () => asked++);
      await s.listen();
      await deliver(response(actionId: addSpend));
      expect(asked, 1);
      expect(s.tapPending.value, isFalse);
    });

    test('a tap on the reminder itself still opens the Add sheet', () async {
      var asked = 0;
      final s = PlatformReminderScheduler(onAddSpend: () => asked++);
      await s.listen();
      await deliver(response());
      expect(s.takeTap(), isTrue);
      expect(s.takeTap(), isFalse, reason: 'once');
      expect(asked, 0);
    });

    test('the app started by "Add a spend": asked for once, and no tap', () async {
      launch = {
        'notificationLaunchedApp': true,
        'notificationResponse': response(actionId: addSpend),
      };
      var asked = 0;
      final s = PlatformReminderScheduler(onAddSpend: () => asked++);
      await s.listen();
      expect(asked, 1);
      expect(s.tapPending.value, isFalse);
    });

    test('the app started by the reminder itself: a tap, as before', () async {
      launch = {
        'notificationLaunchedApp': true,
        'notificationResponse': response(),
      };
      var asked = 0;
      final s = PlatformReminderScheduler(onAddSpend: () => asked++);
      await s.listen();
      expect(s.takeTap(), isTrue);
      expect(asked, 0);
    });

    test('main hands "Add a spend" to the shortcut\'s path', () {
      final main = File('lib/main.dart')
          .readAsStringSync()
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(
        main,
        contains(
          'PlatformReminderScheduler(onAddSpend: launchActions.askAddSpend)',
        ),
      );
      expect(main, contains('launchActions: launchActions,'));
    });
  });
}
