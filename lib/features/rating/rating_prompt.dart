import 'dart:async';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show AnimationStatus, ModalRoute;

import '../../core/app_lock.dart';
import '../../core/clock.dart';
import '../../core/local_day.dart';
import '../../core/local_prefs.dart';
import '../../rating_rules/rating_rules.dart';

/// The channel MainActivity.kt and AppDelegate.swift answer on, and its one
/// method (tests check that all three sides use these names).
const reviewChannel = 'com.burrowsoft.piggybow/review';
const requestReviewMethod = 'requestReview';

/// The store's own rating prompt: Play In-App Review on Android, StoreKit on
/// the iPhone, through the app's own channel (no plugin). Asked at a happy
/// moment, after that moment's own screen and never over a dialog, a sheet
/// or the lock screen: a goal reached (on its celebration) or the 30th noted
/// day (once the Add sheet is gone). At most once every 90 days, and never
/// before the app is 14 days old (rating_rules.dart). Whether the store's
/// dialog then shows is the store's call, and it never says.
class RatingPrompt {
  RatingPrompt({
    required this.prefs,
    required this.clock,
    required this.localDay,
    this.lock,
  });

  /// Where the two dates are kept.
  final LocalPrefs prefs;
  final Clock clock;

  /// The phone's own zone: the days counted are its days.
  final LocalDay localDay;

  /// The app lock, if on: nothing is asked while it covers the app.
  final AppLock? lock;

  static const _channel = MethodChannel(reviewChannel);

  /// Keeps the day the app was first seen: at start, on the first run that
  /// lacks it (after Delete everything, at the next happy moment).
  Future<void> noteFirstSeen() async {
    if (prefs.ratingFirstSeen != null) return;
    await prefs.setRatingFirstSeen(ratingDay(clock.nowUtc(), localDay.zone));
  }

  /// A goal reached: its celebration is on screen, with nothing over it.
  Future<void> goalReached() => _maybeAsk();

  /// An entry added with the Add sheet, once the sheet is gone: [notedDays]
  /// is how many days the person has noted something on, ever. Only the 30th
  /// asks; the days after it never do.
  Future<void> entryAdded({required int notedDays}) async {
    if (notedDays == ratingNotedDay) await _maybeAsk();
  }

  /// Asks the store when the rules allow. "Last asked" is kept before the
  /// call, whether the dialog then shows or not, so a second happy moment
  /// meanwhile asks nothing.
  Future<void> _maybeAsk() async {
    try {
      if (prefs.ratingFirstSeen == null) {
        await noteFirstSeen();
        return;
      }
      if (lock?.locked ?? false) return;
      final now = clock.nowUtc();
      final zone = localDay.zone;
      final may = mayAskForRating(
        nowUtc: now,
        zone: zone,
        firstSeen: prefs.ratingFirstSeen,
        lastAsked: prefs.ratingLastAsked,
      );
      if (!may) return;
      await prefs.setRatingLastAsked(ratingDay(now, zone));
      await _channel.invokeMethod<void>(requestReviewMethod);
    } on Object {
      // Quiet: never an error to the person, and never a retry (the day is
      // kept, so the next ask waits its 90 days).
    }
  }
}

/// Completes once [route] has finished coming in (at once if it has), or
/// was dismissed meanwhile.
Future<void> transitionDone(ModalRoute<Object?> route) {
  final animation = route.animation;
  if (animation == null || animation.status == AnimationStatus.completed) {
    return Future<void>.value();
  }
  final done = Completer<void>();
  void listener(AnimationStatus status) {
    if (status != AnimationStatus.completed &&
        status != AnimationStatus.dismissed) {
      return;
    }
    animation.removeStatusListener(listener);
    done.complete();
  }

  animation.addStatusListener(listener);
  return done.future;
}
