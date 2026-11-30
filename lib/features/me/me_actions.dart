import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/clock.dart';
import '../../core/services.dart';
import '../../data/device_backend.dart';
import '../../export/csv_export.dart';
import '../../journal/category.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../money/rate.dart';
import '../../session/app_session.dart';
import '../../suggestions/suggestion.dart';

/// The folders in the app's own cache that hold export files: ours, and the
/// one share_plus copies a file into for the share sheet.
const _exportFolders = ['export', 'share_plus'];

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

/// The suggestions on the phone as a CSV (csv_export.dart), newest first:
/// this install's and those a backup brought, each once; null when there
/// are none. Dates are the phone's local days.
Future<String?> suggestionsCsv(AppServices services) async {
  final store = services.journal;
  final items = <String, Suggestion>{
    for (final s in [
      ...await store.suggestions(),
      ...await store.keptSuggestions(),
    ])
      s.id: s,
  };
  if (items.isEmpty) return null;
  final zone = services.localDay.zone;
  String day(DateTime at) => wireDate(Clock.localDateOf(at, zone));
  return buildSuggestionsCsv([
    for (final s in Suggestion.newestFirst(items.values))
      SuggestionCsvRow(
        localDate: day(s.createdAt),
        suggestion: s.body,
        reply: s.reply,
        replyDate: switch (s.repliedAt) {
          final at? when s.reply != null => day(at),
          _ => null,
        },
      ),
  ]);
}

/// Me → Export my data: the file piggybow-YYYY-MM-DD.csv (UTF-8 with a BOM)
/// goes through the share sheet, with suggestions.csv next to it when there
/// are suggestions, and nothing else in the share (no subject, no text);
/// both are deleted once the sheet returns. On an iPad the sheet will need an
/// origin rect (sharePositionOrigin) when iOS ships.
Future<void> exportJournal(
  AppServices services, {
  AppLocalizations? l10n,
  Future<Directory> Function()? cache,
  Future<void> Function(List<XFile> files)? share,
}) async {
  final root = await (cache ?? getTemporaryDirectory)();
  final folder = Directory('${root.path}/export');
  await folder.create(recursive: true);
  final file = File(
    '${folder.path}/${csvFileName(services.localDay.today)}',
  );
  final files = [file];
  try {
    await file.writeAsString(await journalCsv(services, l10n: l10n));
    final suggestions = await suggestionsCsv(services);
    if (suggestions != null) {
      final second = File('${folder.path}/$suggestionsCsvName');
      files.add(second);
      await second.writeAsString(suggestions);
    }
    await (share ?? _shareSheet)([
      for (final f in files) XFile(f.path, mimeType: 'text/csv'),
    ]);
  } finally {
    for (final f in files) {
      if (await f.exists()) await f.delete();
    }
  }
}

Future<void> _shareSheet(List<XFile> files) =>
    SharePlus.instance.share(ShareParams(files: files));

/// Me → Delete all my data (plan §3.8, the §4.7 wipe list, decision 67):
/// the journal; the scheduled reminders; the app lock's secure storage,
/// every id (only after the journal is gone); every pref (the device
/// account, its reminder, language, appearance and the rest); the app's
/// whole cache (every export file, any copy a plugin made); Plus's launch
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
  // The suggestions' own id the same way, whether or not tips were ever on:
  // forgotten on the server with every suggestion, now or at a later start.
  // The phone's copy goes with the journal, the box's text with the prefs.
  String? suggestionsForget;
  await step(
    () async => suggestionsForget = await services.suggestions?.eraseBegin(),
  );
  // Then the journal. Only once it is gone do the lock, the prefs and the
  // account go: a journal still on the phone keeps its PIN and its account,
  // so this wipe (which Forgot PIN's erase reuses) is never a way past the
  // lock (decision 67, amended).
  final journalGone = await step(services.journal.wipe);
  await step(services.reminders.cancelAll);
  await step(() => clearCache(cache: cache));
  await step(() async => services.plus?.forget());
  if (!journalGone) return false;
  await step(() async => services.appLock?.eraseAll());
  await step(() async => services.pigTips?.eraseEnd(tipsDelete));
  await step(() async => services.suggestions?.eraseEnd(suggestionsForget));
  await step(session.prefs.clear);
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
