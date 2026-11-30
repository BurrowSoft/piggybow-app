// "Your suggestions", the app's side (a Plus perk): a suggestion sent to
// the team, the team's replies read in the app, a suggestion deleted, and
// everything forgotten with Delete all my data. The suggestions have their
// own anonymous id, made on the first send only, apart from pig tips' id:
// turning tips off never touches it. Only what the person writes, the
// app's language, the anonymous id and the IP address (as with any
// connection) are sent. Never to an AI.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/app_lock.dart' show SecretStore;
import '../core/clock.dart';
import '../journal/journal_store.dart';
import '../tips/tips_endpoint.dart';
import '../tips/tips_http.dart';
import 'suggestion.dart';

/// What a send came to. Every outcome but [sent] keeps the person's text.
enum SendOutcome {
  /// The team has it: it shows in the list as sent.
  sent,

  /// Three today already (the server's day, UTC).
  used,

  /// The day's limit for everyone is reached.
  cap,

  /// Suggestions are switched off on the server for now.
  off,

  /// No answer: no connection, or none in time.
  offline,

  /// Anything else (the server refused the text, or answered oddly).
  failed,
}

abstract interface class Suggestions {
  /// This install's suggestions and their replies, newest first: they can
  /// be deleted.
  ValueListenable<List<Suggestion>> get items;

  /// What a restored backup brought from another install, newest first:
  /// read-only (no delete, no dot), since that install's id holds them.
  ValueListenable<List<Suggestion>> get kept;

  /// A reply not seen yet: the dot on Me's "Suggest an idea" row.
  ValueListenable<bool> get replyWaiting;

  /// "Your suggestions" opened: the dot cleared, the server told so, and
  /// the list asked again. Never throws.
  Future<void> opened();

  /// The list asked again, best effort. Never throws.
  Future<void> refresh();

  /// Sends [text] (trimmed; 1 to [Suggestion.maxBody] characters) in the
  /// app's language [lang]. The first send makes the suggestions' own
  /// anonymous id. Never throws.
  Future<SendOutcome> send(String text, {required String lang});

  /// ⋮ → Delete: one of [items] off the screen and the phone's copy at
  /// once, nothing sent yet, while Undo is offered. Returns it, for
  /// [putBack]; null when it isn't one of [items]. Never throws.
  Future<Suggestion?> hide(String id);

  /// Undo: a hidden one back on the screen and in the phone's copy, as it
  /// was. Nothing is sent. Never throws.
  Future<void> putBack(Suggestion item);

  /// The delete for good, once Undo has gone unused: one of [items], or one
  /// [hide] took off, deleted on the server now or, with no connection, at a
  /// later start or resume. Never throws.
  Future<void> delete(String id);

  /// Delete all my data, before the phone's secure storage is erased: the
  /// suggestions' id forgotten on the server (with every suggestion), tried
  /// now. Returns what's still to send, for [eraseEnd].
  Future<String?> eraseBegin();

  /// Delete all my data, after the erase: what [eraseBegin] couldn't send
  /// yet is kept again and sent at a later start or resume.
  Future<void> eraseEnd(String? pending);
}

/// The suggestions client: the same project and transport as pig tips
/// ([TipsEndpoint], [TipsHttp]), its own session in [SecretStore] (never in
/// a backup), and the phone's copy of the list in the journal.
class SuggestionsService implements Suggestions {
  SuggestionsService({
    required this._endpoint,
    required this._http,
    required this._store,
    required this._journal,
    required this._clock,
    required this._plusActive,
  });

  final TipsEndpoint _endpoint;
  final TipsHttp _http;
  final SecretStore _store;
  final JournalStore _journal;
  final Clock _clock;
  final bool Function() _plusActive;

  /// The suggestions' own anonymous session (never pig tips').
  static const sessionKey = 'suggestions_session';

  /// A forgotten session whose server delete is still to send.
  static const forgetKey = 'suggestions_forget';

  /// Suggestions deleted on the phone whose server delete is still to send.
  static const deletesKey = 'suggestions_deletes';

  /// Replies seen on the phone, the server not told yet.
  static const seenKey = 'suggestions_seen';

  /// Deleted on the screen with Undo still offered: off the list and the
  /// phone's copy, not yet in [deletesKey]. Kept on the phone, so an app
  /// closed during Undo's time still deletes them at its next start.
  static const hiddenKey = 'suggestions_hidden';

  static const timeout = Duration(seconds: 15);

  static const sendPath = '/functions/v1/suggestions/send';
  static const listPath = '/functions/v1/suggestions/list';
  static const seenPath = '/functions/v1/suggestions/seen';
  static const deletePath = '/functions/v1/suggestions/delete';
  static const forgetPath = '/functions/v1/suggestions/forget';
  static const signupPath = '/auth/v1/signup';
  static const refreshPath = '/auth/v1/token?grant_type=refresh_token';

  final _items = ValueNotifier<List<Suggestion>>(const []);
  final _kept = ValueNotifier<List<Suggestion>>(const []);
  final _replyWaiting = ValueNotifier<bool>(false);

  @override
  ValueListenable<List<Suggestion>> get items => _items;

  @override
  ValueListenable<List<Suggestion>> get kept => _kept;

  @override
  ValueListenable<bool> get replyWaiting => _replyWaiting;

  bool _listening = false;

  /// Network and session work, one at a time.
  Future<void>? _tail;

  /// At start: the phone's copy; a copy left without its id (the id didn't
  /// come with the journal) becomes read-only; then, for a Plus user who
  /// has sent one, the list asked again (light: no dot is pushed); and
  /// what's still to send.
  Future<void> load() async {
    if (!_listening) {
      _listening = true;
      // A restore or Delete all changes the copies.
      _journal.addListener(_onJournal);
    }
    // Deletes whose Undo the app closed on: for good now, never shown again.
    try {
      final pending = await _readIds(hiddenKey);
      if (pending.isNotEmpty) {
        await _writeDeletes({...await _readDeletes(), ...pending}.toList());
        await _store.delete(hiddenKey);
      }
    } on Object {
      // Tried again at the next start.
    }
    if (await _readSession(sessionKey) == null) await _orphanCopy();
    await _readCopies();
    if (_plusActive()) await refresh();
    await resumePending();
  }

  void _onJournal() => unawaited(_readCopies().then((_) {}, onError: (Object _) {}));

  Future<void> _readCopies() async {
    final live = await _journal.suggestions();
    final kept = await _journal.keptSuggestions();
    final ids = {for (final s in live) s.id};
    if (!listEquals(_items.value, live)) _items.value = live;
    final readOnly = [for (final s in kept) if (!ids.contains(s.id)) s];
    if (!listEquals(_kept.value, readOnly)) _kept.value = readOnly;
    _replyWaiting.value = live.any((s) => s.replyWaiting);
  }

  /// This install's copy with no id to answer for it any more: read-only
  /// from now on, beside what a backup brought.
  Future<void> _orphanCopy() async {
    final live = await _journal.suggestions();
    if (live.isEmpty) return;
    final kept = await _journal.keptSuggestions();
    final ids = {for (final s in kept) s.id};
    await _journal.setKeptSuggestions([
      ...kept,
      for (final s in live)
        if (!ids.contains(s.id)) s.copyWith(seen: true),
    ]);
    await _journal.setSuggestions(const []);
  }

  /// What's still to send, best effort: a forgotten id's delete, and
  /// suggestions deleted with no connection. Never throws.
  Future<void> resumePending() => _oneAtATime(() async {
    try {
      await _resumeForget();
      await _sendDeletes();
    } on Object {
      // Tried again at the next start or resume.
    }
  });

  @override
  Future<void> opened() async {
    try {
      final live = await _journal.suggestions();
      if (live.any((s) => s.replyWaiting)) {
        await _journal.setSuggestions([for (final s in live) s.copyWith(seen: true)]);
        await _store.write(seenKey, 'true');
      }
      _replyWaiting.value = false;
    } on Object {
      // The dot comes back with the next list.
    }
    await refresh();
  }

  @override
  Future<void> refresh() => _oneAtATime(() async {
    try {
      if (await _readSession(sessionKey) == null) return;
      await _sendSeen();
      await _sendDeletes();
      final res = await _call(sessionKey, listPath, '{}');
      if (res == null || res.status != 200) return;
      final json = _decode(res.body);
      final list = json is Map ? json['items'] : null;
      if (list is! List) return;
      final deleting = {...await _readDeletes(), ..._hidden};
      final items = [
        for (final item in list)
          if (Suggestion.fromJson(item) case final s? when !deleting.contains(s.id)) s,
      ];
      await _journal.setSuggestions(Suggestion.newestFirst(items));
      await _readCopies();
    } on Object {
      // The phone's copy stays as it was.
    }
  });

  /// The replies seen on the phone, told to the server. Throws with no
  /// answer.
  Future<void> _sendSeen() async {
    if (await _store.read(seenKey) == null) return;
    final res = await _call(sessionKey, seenPath, '{}');
    if (res == null || res.status < 500) await _store.delete(seenKey);
  }

  @override
  Future<SendOutcome> send(String text, {required String lang}) {
    final body = Suggestion.sendable(text);
    if (body == null) return Future.value(SendOutcome.failed);
    return _oneAtATime(() async {
      try {
        if (await _readSession(sessionKey) == null) {
          // An earlier id still to forget goes first, best effort.
          try {
            await _resumeForget();
          } on Object {
            // Sent later.
          }
          if (!await _signUp()) return SendOutcome.failed;
        }
        final payload = jsonEncode({'body': body, 'lang': lang});
        var res = await _call(sessionKey, sendPath, payload);
        if (res == null) {
          // The id is gone on the server: a new one, once.
          if (!await _signUp()) return SendOutcome.failed;
          res = await _call(sessionKey, sendPath, payload);
          if (res == null) return SendOutcome.failed;
        }
        return await _sent(res, body);
      } on Object {
        return SendOutcome.offline;
      }
    });
  }

  Future<SendOutcome> _sent(TipsResponse res, String body) async {
    final json = _decode(res.body);
    final code = json is Map ? json['code'] : null;
    switch (res.status) {
      case 201:
        final id = json is Map ? json['id'] : null;
        final created = json is Map ? json['created_at'] : null;
        final at = created is String ? DateTime.tryParse(created) : null;
        if (id is String && id.isNotEmpty && id.length <= Suggestion.maxId) {
          final item = Suggestion(id: id, body: body, createdAt: (at ?? _clock.nowUtc()).toUtc());
          final live = await _journal.suggestions();
          await _journal.setSuggestions([item, for (final s in live) if (s.id != id) s]);
          await _readCopies();
        }
        return SendOutcome.sent;
      case 429:
        return switch (code) {
          'used' => SendOutcome.used,
          'cap' => SendOutcome.cap,
          _ => SendOutcome.failed,
        };
      // Switched off, or not set up yet: a short break either way.
      case 503:
        return SendOutcome.off;
      default:
        return SendOutcome.failed;
    }
  }

  /// A new anonymous id for the suggestions. False when the server refused;
  /// throws with no answer.
  Future<bool> _signUp() async {
    final res = await _auth(signupPath, const {});
    final session = res.status == 200 ? _Session.fromAuth(res.body, _clock.nowUtc()) : null;
    if (session == null) return false;
    await _orphanCopy();
    await _store.delete(deletesKey);
    await _store.delete(seenKey);
    await _store.write(sessionKey, jsonEncode(session.toJson()));
    return true;
  }

  /// Taken off by [hide], Undo still offered: kept out of every list.
  final _hidden = <String>{};

  @override
  Future<Suggestion?> hide(String id) async {
    try {
      final live = await _journal.suggestions();
      final item = live.where((s) => s.id == id).firstOrNull;
      if (item == null) return null;
      _hidden.add(id);
      await _writeIds(hiddenKey, _hidden.toList());
      await _journal.setSuggestions([for (final s in live) if (s.id != id) s]);
      await _readCopies();
      return item;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> putBack(Suggestion item) async {
    if (!_hidden.remove(item.id)) return;
    try {
      await _writeIds(hiddenKey, _hidden.toList());
      final live = await _journal.suggestions();
      if (live.any((s) => s.id == item.id)) return;
      await _journal.setSuggestions([...live, item]);
      await _readCopies();
    } on Object {
      // The next list brings it back.
    }
  }

  @override
  Future<void> delete(String id) async {
    try {
      final live = await _journal.suggestions();
      final wasHidden = _hidden.remove(id);
      if (wasHidden) await _writeIds(hiddenKey, _hidden.toList());
      if (!wasHidden && !live.any((s) => s.id == id)) return;
      if (live.any((s) => s.id == id)) {
        await _journal.setSuggestions([for (final s in live) if (s.id != id) s]);
        await _readCopies();
      }
      await _writeDeletes({...await _readDeletes(), id}.toList());
    } on Object {
      return;
    }
    await resumePending();
  }

  /// The queued deletes; each one sent is done for good (deleted, or gone
  /// already). Throws with no answer, keeping the rest.
  Future<void> _sendDeletes() async {
    var queue = await _readDeletes();
    while (queue.isNotEmpty) {
      final id = queue.first;
      final res = await _call(sessionKey, deletePath, jsonEncode({'id': id}));
      // No id left to delete with: nothing ever could.
      if (res == null) {
        await _store.delete(deletesKey);
        return;
      }
      if (res.status >= 500) return;
      queue = [for (final q in await _readDeletes()) if (q != id) q];
      await _writeDeletes(queue);
    }
  }

  @override
  Future<String?> eraseBegin() async {
    await _oneAtATime(() async {
      final session = await _readSession(sessionKey);
      // Every suggestion goes with the id: no single delete is left to send.
      await _store.delete(deletesKey);
      await _store.delete(seenKey);
      if (session != null) {
        await _store.write(forgetKey, jsonEncode(session.toJson()));
        await _store.delete(sessionKey);
      }
    });
    _hidden.clear();
    await _store.delete(hiddenKey);
    _items.value = const [];
    _kept.value = const [];
    _replyWaiting.value = false;
    await resumePending();
    return _store.read(forgetKey);
  }

  @override
  Future<void> eraseEnd(String? pending) async {
    if (_Session.fromJson(_decode(pending)) == null) return;
    await _store.write(forgetKey, pending!);
    unawaited(resumePending());
  }

  Future<void> _resumeForget() async {
    if (await _readSession(forgetKey) == null) return;
    final res = await _call(forgetKey, forgetPath, '{}');
    // Forgotten, or gone already (no session left, or still refused).
    if (res == null || res.status == 204 || res.status == 401) {
      await _store.delete(forgetKey);
    }
  }

  /// [path] with [key]'s session: its token refreshed first when it has run
  /// out, and once more after a 401. Null when there's no session, or the
  /// server refused its refresh (the session is then gone). Throws with no
  /// answer.
  Future<TipsResponse?> _call(String key, String path, String body) async {
    var session = await _readSession(key);
    if (session == null) return null;
    if (!_clock.nowUtc().isBefore(session.expiresAt)) {
      session = await _refresh(key, session);
      if (session == null) return null;
    }
    var res = await _post(path, body, session.access);
    if (res.status == 401) {
      session = await _refresh(key, session);
      if (session == null) return null;
      res = await _post(path, body, session.access);
    }
    return res;
  }

  /// A new access token for [session]. Refused (4xx): the session is gone,
  /// and this install's copy becomes read-only. Throws with no answer or a
  /// server error.
  Future<_Session?> _refresh(String key, _Session session) async {
    final res = await _auth(refreshPath, {'refresh_token': session.refresh});
    if (res.status == 200) {
      final fresh = _Session.fromAuth(res.body, _clock.nowUtc());
      if (fresh != null) {
        await _store.write(key, jsonEncode(fresh.toJson()));
        return fresh;
      }
    }
    if (res.status >= 400 && res.status < 500) {
      await _store.delete(key);
      if (key == sessionKey) {
        await _store.delete(deletesKey);
        await _store.delete(seenKey);
        await _orphanCopy();
        await _readCopies();
      }
      return null;
    }
    throw StateError('refresh ${res.status}');
  }

  Future<TipsResponse> _post(String path, String body, String access) => _http.post(
    _endpoint.at(path),
    headers: {
      'apikey': _endpoint.publishableKey,
      'Authorization': 'Bearer $access',
      if (_endpoint.region.isNotEmpty) 'x-region': _endpoint.region,
    },
    body: body,
    timeout: timeout,
  );

  Future<TipsResponse> _auth(String path, Map<String, String> body) => _http.post(
    _endpoint.at(path),
    headers: {'apikey': _endpoint.publishableKey},
    body: jsonEncode(body),
    timeout: timeout,
  );

  Future<_Session?> _readSession(String key) async => _Session.fromJson(_decode(await _store.read(key)));

  Future<List<String>> _readDeletes() => _readIds(deletesKey);

  Future<void> _writeDeletes(List<String> ids) => _writeIds(deletesKey, ids);

  Future<List<String>> _readIds(String key) async {
    final json = _decode(await _store.read(key));
    if (json is! List) return [];
    return [for (final id in json) if (id is String && id.isNotEmpty) id];
  }

  Future<void> _writeIds(String key, List<String> ids) =>
      ids.isEmpty ? _store.delete(key) : _store.write(key, jsonEncode(ids));

  Future<T> _oneAtATime<T>(Future<T> Function() task) {
    final before = _tail;
    final run = before == null ? task() : before.then((_) => task());
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }
}

Object? _decode(String? text) {
  if (text == null || text.isEmpty) return null;
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// The suggestions' anonymous session, as kept on the phone.
@immutable
class _Session {
  const _Session({required this.access, required this.refresh, required this.expiresAt});

  final String access;
  final String refresh;

  /// UTC, a minute before the token really runs out.
  final DateTime expiresAt;

  Map<String, String> toJson() => {
    'access': access,
    'refresh': refresh,
    'expires_at': expiresAt.toUtc().toIso8601String(),
  };

  static _Session? fromJson(Object? json) {
    if (json is! Map) return null;
    final access = json['access'], refresh = json['refresh'], expires = json['expires_at'];
    if (access is! String || refresh is! String || expires is! String) return null;
    final at = DateTime.tryParse(expires);
    if (access.isEmpty || refresh.isEmpty || at == null) return null;
    return _Session(access: access, refresh: refresh, expiresAt: at.toUtc());
  }

  /// From an auth answer (sign-up or refresh): its tokens and lifetime.
  static _Session? fromAuth(String body, DateTime now) {
    final json = _decode(body);
    if (json is! Map) return null;
    final access = json['access_token'], refresh = json['refresh_token'], expiresIn = json['expires_in'];
    if (access is! String || access.isEmpty || refresh is! String || refresh.isEmpty) return null;
    final seconds = expiresIn is int && expiresIn > 120 ? expiresIn : 3600;
    return _Session(
      access: access,
      refresh: refresh,
      expiresAt: now.toUtc().add(Duration(seconds: seconds - 60)),
    );
  }
}

/// For tests and fixtures: answers as set, sends nothing.
class FakeSuggestions implements Suggestions {
  FakeSuggestions({
    List<Suggestion> items = const [],
    List<Suggestion> kept = const [],
    this.outcome = SendOutcome.sent,
    DateTime? now,
  }) : _items = ValueNotifier(items),
       _kept = ValueNotifier(kept),
       _replyWaiting = ValueNotifier(items.any((s) => s.replyWaiting)),
       now = now ?? DateTime.utc(2026, 10, 2, 1, 30);

  final ValueNotifier<List<Suggestion>> _items;
  final ValueNotifier<List<Suggestion>> _kept;
  final ValueNotifier<bool> _replyWaiting;

  /// What [send] answers.
  SendOutcome outcome;

  /// When a sent one was sent.
  DateTime now;

  /// [delete]'s server call has no answer: queued instead.
  bool offline = false;

  /// What was sent (text, language), deleted on the server, queued, and how
  /// many times the screen opened; Delete all's steps.
  final sent = <(String, String)>[];
  final deleted = <String>[];
  final queued = <String>[];
  int opens = 0;
  final erased = <String>[];

  @override
  ValueListenable<List<Suggestion>> get items => _items;

  @override
  ValueListenable<List<Suggestion>> get kept => _kept;

  @override
  ValueListenable<bool> get replyWaiting => _replyWaiting;

  /// A reply arrives for [id], not seen yet.
  void replyTo(String id, String reply, DateTime at) {
    _items.value = [
      for (final s in _items.value)
        s.id == id
            ? Suggestion(id: s.id, body: s.body, createdAt: s.createdAt, reply: reply, repliedAt: at, seen: false)
            : s,
    ];
    _replyWaiting.value = true;
  }

  @override
  Future<void> opened() async {
    opens++;
    _items.value = [for (final s in _items.value) s.copyWith(seen: true)];
    _replyWaiting.value = false;
  }

  @override
  Future<void> refresh() async {}

  @override
  Future<SendOutcome> send(String text, {required String lang}) async {
    final body = Suggestion.sendable(text);
    if (body == null) return SendOutcome.failed;
    sent.add((body, lang));
    if (outcome == SendOutcome.sent) {
      _items.value = [
        Suggestion(id: 'sent-${sent.length}', body: body, createdAt: now),
        ..._items.value,
      ];
    }
    return outcome;
  }

  /// Taken off by [hide], Undo still offered.
  final hidden = <String, Suggestion>{};

  @override
  Future<Suggestion?> hide(String id) async {
    final item = _items.value.where((s) => s.id == id).firstOrNull;
    if (item == null) return null;
    hidden[id] = item;
    _items.value = [for (final s in _items.value) if (s.id != id) s];
    return item;
  }

  @override
  Future<void> putBack(Suggestion item) async {
    if (hidden.remove(item.id) == null) return;
    _items.value = Suggestion.newestFirst([..._items.value, item]);
  }

  @override
  Future<void> delete(String id) async {
    final wasHidden = hidden.remove(id) != null;
    if (!wasHidden && !_items.value.any((s) => s.id == id)) return;
    _items.value = [for (final s in _items.value) if (s.id != id) s];
    (offline ? queued : deleted).add(id);
  }

  @override
  Future<String?> eraseBegin() async {
    erased.add('begin');
    _items.value = const [];
    _kept.value = const [];
    _replyWaiting.value = false;
    return null;
  }

  @override
  Future<void> eraseEnd(String? pending) async {
    erased.add('end');
  }
}
