import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/device.dart' show tellNightMode;
import '../../core/services.dart';
import '../../data/device_backend.dart';
import '../../export/csv_export.dart';
import '../../export/wants_csv.dart';
import '../../journal/category.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/currency.dart';
import '../../money/rate.dart';
import '../../session/app_session.dart';
import '../widget/widget_bridge.dart' show WidgetBridge;

/// The folders in the app's own cache that hold export files: ours, the
/// one share_plus copies a file into for the share sheet, the one
/// PiggybowActivity copies a backup file picked to restore into, and the
/// iPhone's backup work folder (backup_native.dart), which its picker
/// copies a picked file into too.
const _exportFolders = ['export', 'share_plus', 'restore', 'backup-work'];

/// A folder named by a random id (8-4-4-4-12 hex), as plugins name the copy
/// they make of a picked or shared file.
final _randomId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

String _name(FileSystemEntity entity) =>
    entity.path.split(RegExp(r'[/\\]')).lastWhere((s) => s.isNotEmpty);

/// Removes every export file left in the cache, at each start: an export
/// lives only while it's being shared. A copy a plugin left in a folder
/// named by a random id goes too; the rest of the cache is its owners'.
Future<void> sweepExports({Future<Directory> Function()? cache}) async {
  final root = await (cache ?? getTemporaryDirectory)();
  if (!await root.exists()) return;
  await for (final entity in root.list()) {
    final name = _name(entity);
    if (entity is Directory &&
        (_exportFolders.contains(name) || _randomId.hasMatch(name))) {
      await entity.delete(recursive: true);
    }
  }
}

/// Delete everything: the app's whole cache, whatever is in it (export
/// files, and any copy a plugin made), so "erases everything Piggybow
/// stored" stays true.
Future<void> clearCache({Future<Directory> Function()? cache}) async {
  final root = await (cache ?? getTemporaryDirectory)();
  if (!await root.exists()) return;
  await for (final entity in root.list()) {
    await entity.delete(recursive: true);
  }
}

/// The journal as a CSV (plan §3.8, csv_export.dart): oldest first, a save
/// to a goal names it, a spend's category has its name beside its id (a
/// built-in's in [l10n]'s language, the app's; English when none is given).
Future<String> journalCsv(
  AppServices services, {
  AppLocalizations? l10n,
}) async {
  final store = services.journal;
  final words = l10n ?? lookupAppLocalizations(const Locale('en'));
  final goals = {for (final g in await store.goals()) g.id: g.name};
  final customs = {for (final c in await store.customCategories()) c.id: c};
  // Each repeat's kind, stopped ones too: their entries still say so.
  final repeats = {
    for (final r in await store.repeats()) r.id: r.schedule.kind.id,
  };
  final entries = await store.entries();
  final home = await store.currency() ?? 'USD';
  return buildCsv([
    for (final e in entries.reversed)
      CsvRow(
        localDate: e.localDate,
        type: e.type.id,
        amountMinor: e.amountMinor,
        currency: e.currency,
        category: e.categoryId,
        categoryName: switch (e.categoryId) {
          final id? => categoryName(words, id, customs),
          null => null,
        },
        feeling: e.feeling?.id,
        note: e.note,
        goalName: e.goalId == null ? null : goals[e.goalId],
        repeat: e.repeatId == null ? null : repeats[e.repeatId],
        homeMinor: e.homeMinor,
        homeCurrency: home,
        rateText: e.rate == null ? '' : rateText(e.rate!, currency: e.currency, home: home),
      ),
  ]);
}

/// The wait list (feature 35) as Export's second file, or null when it's
/// empty: no file then.
Future<String?> wantsCsv(AppServices services) async {
  final wants = await services.journal.wants();
  return wants.isEmpty ? null : buildWantsCsv(wants);
}

/// Me → Export my data: the file piggybow-YYYY-MM-DD.csv (UTF-8 with a BOM)
/// and, with a wait list, piggybow-wants-YYYY-MM-DD.csv beside it (feature
/// 35) go through the share sheet, with nothing else in the share (no
/// subject, no text), and are deleted once the sheet returns. [origin] is
/// the Export row's place on screen: on an iPad the sheet points from it
/// (Piggybow is an iPhone app, but iPads run iPhone apps too).
Future<void> exportJournal(
  AppServices services, {
  AppLocalizations? l10n,
  Future<Directory> Function()? cache,
  Future<void> Function(List<XFile> files, Rect? origin)? share,
  Rect? origin,
}) async {
  final root = await (cache ?? getTemporaryDirectory)();
  final folder = Directory('${root.path}/export');
  await folder.create(recursive: true);
  final today = services.localDay.today;
  final files = [File('${folder.path}/${csvFileName(today)}')];
  try {
    await files.first.writeAsString(await journalCsv(services, l10n: l10n));
    final wants = await wantsCsv(services);
    if (wants != null) {
      final second = File('${folder.path}/${wantsCsvFileName(today)}');
      files.add(second);
      await second.writeAsString(wants);
    }
    await (share ?? _shareSheet)([
      for (final f in files) XFile(f.path, mimeType: 'text/csv'),
    ], origin);
  } finally {
    for (final f in files) {
      if (await f.exists()) await f.delete();
    }
  }
}

Future<void> _shareSheet(List<XFile> files, Rect? origin) =>
    SharePlus.instance.share(
      ShareParams(files: files, sharePositionOrigin: origin),
    );

/// Me → Delete all my data (plan §3.8, the §4.7 wipe list, decision 67):
/// the journal; the scheduled reminders; the app lock's secure storage,
/// every id (only after the journal is gone); every pref (the device
/// account, its reminder, language, appearance and the rest), and the
/// appearance's copy Android keeps for the launch screen (Android 12+: the
/// phone's again); the app's whole cache (every export file, any copy a
/// plugin made); the home-screen widget's last snapshot, whatever Plus says (F-WG-1); Plus's launch
/// hint (the store's own record of a subscription stays: erasing the app
/// never cancels it); pig tips' anonymous id, deleted on the server now or,
/// with no connection, at a later start. Then a fresh device account, and
/// onboarding from O1. The lock, the
/// prefs and the account go only after the journal did; the other steps run
/// even if one fails; false when any did (Me says so and offers Try again).
/// Crash reports keep no cache while the build has no Sentry DSN (v0.1).
Future<bool> deleteEverything(
  AppServices services,
  AppSession session, {
  Future<Directory> Function()? cache,
  WidgetBridge? widget,
}) async {
  var done = true;
  Future<bool> step(Future<void> Function() run) async {
    try {
      await run();
      return true;
    } on Object catch (error, stack) {
      done = false;
      // The person sees "Not everything was erased"; a debug build or a
      // test also says which step and why (never a release build).
      assert(() {
        debugPrint('Delete everything: a step failed: $error\n$stack');
        return true;
      }());
      return false;
    }
  }

  // Pig tips first: off, and the anonymous id deleted on the server (its
  // reports first). With no connection, that delete is kept through the
  // erase below and sent at a later start.
  String? tipsDelete;
  await step(() async => tipsDelete = await services.pigTips?.eraseBegin());
  // Then the journal. Only once it is gone do the lock, the prefs and the
  // account go: a journal still on the phone keeps its PIN and its account,
  // so this wipe (which Forgot PIN's erase reuses) is never a way past the
  // lock (decision 67, amended).
  final journalGone = await step(services.journal.wipe);
  await step(services.reminders.cancelAll);
  await step(() => clearCache(cache: cache));
  // The widget's own store too, with or without Plus: a build without it
  // never mounts the widget's sync, but an earlier build may have left one.
  // With Plus, WidgetSync also writes at once on Delete everything: its
  // write (the empty journal's snapshot) and this clear may land in either
  // order. Either way nothing from before stays.
  await step((widget ?? services.widget).clear);
  await step(() async => services.plus?.forget());
  if (!journalGone) return false;
  // As a fresh install: the phone's currency first, read again from its
  // region (main does the same at a first start), never left as the old
  // journal's, nor USD for want of one.
  await step(
    () => services.journal.setCurrency(
      defaultCurrency(session.device.localeName),
    ),
  );
  await step(() async => services.appLock?.eraseAll());
  await step(() async => services.pigTips?.eraseEnd(tipsDelete));
  await step(session.prefs.clear);
  // Me → Language back to the phone's, at once (the prefs above held it).
  await step(() => session.chooseLanguage(null));
  // And the launch screen's night mode, which Android keeps outside the
  // prefs: the phone's again (Android 12+; quiet elsewhere).
  await step(() => tellNightMode('system'));
  await step(() async {
    final backend = session.account;
    if (backend is DeviceBackend) {
      await backend.startOver(
        timeZone: services.localDay.zone,
        country: session.device.countryCode,
      );
    }
    await session.reloadAccount();
  });
  if (done) services.onboarded.value = false;
  return done;
}
