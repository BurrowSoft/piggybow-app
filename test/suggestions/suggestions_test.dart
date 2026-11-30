import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:piggybow/core/app_lock.dart' show MemorySecretStore;
import 'package:piggybow/core/clock.dart';
import 'package:piggybow/journal/journal_store.dart';
import 'package:piggybow/suggestions/suggestion.dart';
import 'package:piggybow/suggestions/suggestions.dart';
import 'package:piggybow/tips/pig_tips.dart' show PigTipsService;
import 'package:piggybow/tips/tips_endpoint.dart';
import 'package:piggybow/tips/tips_http.dart';

/// The project, faked: answers set per path (with its query), in order.
/// Nothing leaves the test.
class FakeServer implements TipsHttp {
  final paths = <String>[];
  final headers = <Map<String, String>>[];
  final bodies = <String?>[];
  final _answers = <String, List<Object>>{};

  /// Every call throws, as with no connection.
  bool offline = false;

  void answer(String path, Object answer) => (_answers[path] ??= []).add(answer);

  void forget() {
    paths.clear();
    headers.clear();
    bodies.clear();
  }

  @override
  Future<TipsResponse> post(
    Uri url, {
    required Map<String, String> headers,
    String? body,
    required Duration timeout,
  }) async {
    final path = url.hasQuery ? '${url.path}?${url.query}' : url.path;
    paths.add(path);
    this.headers.add(headers);
    bodies.add(body);
    if (offline) throw const SocketException('offline');
    final queue = _answers[path];
    if (queue == null || queue.isEmpty) throw StateError('no answer for $path');
    final next = queue.removeAt(0);
    if (next is TipsResponse) return next;
    throw next;
  }
}

class _Clock extends Clock {
  _Clock(this.now);

  DateTime now;

  @override
  DateTime nowUtc() => now;
}

const signup = SuggestionsService.signupPath;
const refresh = SuggestionsService.refreshPath;
const sendPath = SuggestionsService.sendPath;
const listPath = SuggestionsService.listPath;
const seenPath = SuggestionsService.seenPath;
const deletePath = SuggestionsService.deletePath;
const forgetPath = SuggestionsService.forgetPath;

final endpoint = TipsEndpoint(
  base: Uri.parse('https://project.example.test'),
  publishableKey: 'sb_publishable_test',
  region: 'us-east-1',
);

TipsResponse auth({String access = 'access-1', String refresh = 'refresh-1'}) => TipsResponse(
  200,
  body: jsonEncode({
    'access_token': access,
    'token_type': 'bearer',
    'expires_in': 3600,
    'refresh_token': refresh,
    'user': {'id': 'anon-s', 'is_anonymous': true},
  }),
);

TipsResponse created(String id, {String at = '2026-12-02T02:00:00Z'}) =>
    TipsResponse(201, body: jsonEncode({'id': id, 'created_at': at}));

TipsResponse code(int status, String code) =>
    TipsResponse(status, body: jsonEncode({'code': code}));

TipsResponse listed(List<Map<String, Object?>> items) =>
    TipsResponse(200, body: jsonEncode({'items': items}));

const noContent = TipsResponse(204);

Map<String, Object?> item(
  String id, {
  String body = 'A dark theme, please.',
  String at = '2026-12-01T02:00:00Z',
  String? reply,
  String? repliedAt,
  bool seen = false,
}) => {
  'id': id,
  'body': body,
  'created_at': at,
  'reply': ?reply,
  'replied_at': ?repliedAt,
  'seen': seen,
};

/// The suggestions client against a fake project: the first send makes the
/// suggestions' own anonymous id (never pig tips'), every answer the send
/// route gives, the token's refresh, the list and its dot, a delete now or
/// queued, and Delete all's forget, now or queued.
void main() {
  late FakeServer server;
  late MemorySecretStore store;
  late _Clock clock;
  late JournalStore journal;
  var plusActive = true;

  setUp(() async {
    server = FakeServer();
    store = MemorySecretStore();
    // Wednesday 2 December 2026, 09:00 in Bangkok.
    clock = _Clock(DateTime.utc(2026, 12, 2, 2));
    journal = await JournalStore.inMemory(clock: clock);
    plusActive = true;
  });

  tearDown(() => journal.close());

  SuggestionsService client() => SuggestionsService(
    endpoint: endpoint,
    http: server,
    store: store,
    journal: journal,
    clock: clock,
    plusActive: () => plusActive,
  );

  /// A client that has sent one ('s1'), with what that sent forgotten.
  Future<SuggestionsService> sentOne() async {
    final c = client();
    server
      ..answer(signup, auth())
      ..answer(sendPath, created('s1'));
    expect(await c.send('A dark theme, please.', lang: 'en'), SendOutcome.sent);
    server.forget();
    return c;
  }

  test('the first send: its own anonymous id, then the text and the language, '
      'with the bearer token and the region pin', () async {
    final c = client();
    server
      ..answer(signup, auth())
      ..answer(sendPath, created('s1'));
    expect(await c.send('  A dark theme, please.  ', lang: 'de'), SendOutcome.sent);
    expect(server.paths, [signup, sendPath]);
    expect(server.headers.first, {'apikey': 'sb_publishable_test'});
    expect(server.bodies.first, '{}');
    expect(server.headers.last, {
      'apikey': 'sb_publishable_test',
      'Authorization': 'Bearer access-1',
      'x-region': 'us-east-1',
    });
    expect(jsonDecode(server.bodies.last!), {'body': 'A dark theme, please.', 'lang': 'de'});
    // Its own session: never the tips id.
    expect(store.values.keys, [SuggestionsService.sessionKey]);
    expect(store.values.containsKey(PigTipsService.sessionKey), isFalse);
    // Shown at once as sent, and kept on the phone.
    expect(c.items.value.single.id, 's1');
    expect(c.items.value.single.reply, isNull);
    expect(c.items.value.single.createdAt, DateTime.utc(2026, 12, 2, 2));
    expect((await journal.suggestions()).single.body, 'A dark theme, please.');
    expect(c.replyWaiting.value, isFalse);
  });

  test('the next send uses the same id: no new sign-up', () async {
    final c = await sentOne();
    server.answer(sendPath, created('s2', at: '2026-12-02T03:00:00Z'));
    expect(await c.send('Bigger numbers.', lang: 'en'), SendOutcome.sent);
    expect(server.paths, [sendPath]);
    expect([for (final s in c.items.value) s.id], ['s2', 's1']);
  });

  test('an empty or too long text is never sent', () async {
    final c = client();
    expect(await c.send('   ', lang: 'en'), SendOutcome.failed);
    expect(await c.send('x' * (Suggestion.maxBody + 1), lang: 'en'), SendOutcome.failed);
    expect(Suggestion.sendable('x' * Suggestion.maxBody), hasLength(Suggestion.maxBody));
    expect(server.paths, isEmpty);
  });

  test('every answer of the send route', () async {
    final c = await sentOne();
    final answers = <TipsResponse, SendOutcome>{
      code(400, 'invalid_value'): SendOutcome.failed,
      code(429, 'used'): SendOutcome.used,
      code(429, 'cap'): SendOutcome.cap,
      code(429, 'other'): SendOutcome.failed,
      code(503, 'off'): SendOutcome.off,
      code(503, 'not_configured'): SendOutcome.off,
      const TipsResponse(503): SendOutcome.off,
      const TipsResponse(500): SendOutcome.failed,
      const TipsResponse(200, body: 'not json'): SendOutcome.failed,
    };
    for (final MapEntry(key: answer, value: outcome) in answers.entries) {
      server.answer(sendPath, answer);
      expect(await c.send('One more idea.', lang: 'en'), outcome, reason: '${answer.status} ${answer.body}');
    }
    expect(c.items.value.single.id, 's1', reason: 'nothing else was sent');
    server.offline = true;
    expect(await c.send('One more idea.', lang: 'en'), SendOutcome.offline);
  });

  test('no id yet: no answer is offline, a refused sign-up is failed; nothing is kept', () async {
    final c = client();
    server.offline = true;
    expect(await c.send('An idea.', lang: 'en'), SendOutcome.offline);
    server.offline = false;
    server.answer(signup, const TipsResponse(429));
    expect(await c.send('An idea.', lang: 'en'), SendOutcome.failed);
    expect(store.values, isEmpty);
    expect(c.items.value, isEmpty);
  });

  test('a 401: the token is refreshed once, and the call made again', () async {
    final c = await sentOne();
    server
      ..answer(sendPath, const TipsResponse(401))
      ..answer(refresh, auth(access: 'access-2', refresh: 'refresh-2'))
      ..answer(sendPath, created('s2'));
    expect(await c.send('An idea.', lang: 'en'), SendOutcome.sent);
    expect(server.paths, [sendPath, refresh, sendPath]);
    expect(jsonDecode(server.bodies[1]!), {'refresh_token': 'refresh-1'});
    expect(server.headers.last['Authorization'], 'Bearer access-2');
    expect(store.values[SuggestionsService.sessionKey], contains('access-2'));
  });

  test('a token that has run out is refreshed first', () async {
    final c = await sentOne();
    clock.now = clock.now.add(const Duration(hours: 2));
    server
      ..answer(refresh, auth(access: 'access-2'))
      ..answer(sendPath, created('s2'));
    expect(await c.send('An idea.', lang: 'en'), SendOutcome.sent);
    expect(server.paths, [refresh, sendPath]);
  });

  test('the id gone on the server (its refresh refused): a new one, once, and '
      'what the old one sent stays to read only', () async {
    final c = await sentOne();
    server
      ..answer(sendPath, const TipsResponse(401))
      ..answer(refresh, const TipsResponse(400))
      ..answer(signup, auth(access: 'access-new'))
      ..answer(sendPath, created('s2'));
    expect(await c.send('An idea.', lang: 'en'), SendOutcome.sent);
    expect(server.paths, [sendPath, refresh, signup, sendPath]);
    expect([for (final s in c.items.value) s.id], ['s2']);
    expect([for (final s in c.kept.value) s.id], ['s1']);
  });

  test('the list: newest first, odd items left out, the dot for a reply not '
      'seen; opening the screen clears it and tells the server', () async {
    final c = await sentOne();
    server.answer(
      listPath,
      listed([
        item('s1', reply: 'Thanks, it is on our list.', repliedAt: '2026-12-02T05:00:00Z'),
        item('s3', at: '2026-12-02T01:00:00Z'),
        {'id': 'bad'},
        item('s4', at: '2026-11-30T01:00:00Z', reply: 'Done!', seen: true),
      ]),
    );
    await c.refresh();
    expect(server.paths, [listPath]);
    expect(server.bodies.single, '{}');
    expect([for (final s in c.items.value) s.id], ['s3', 's1', 's4']);
    final s1 = c.items.value[1];
    expect(s1.reply, 'Thanks, it is on our list.');
    expect(s1.repliedAt, DateTime.utc(2026, 12, 2, 5));
    expect(c.replyWaiting.value, isTrue);

    server.forget();
    server
      ..answer(seenPath, noContent)
      ..answer(
        listPath,
        listed([item('s1', reply: 'Thanks, it is on our list.', seen: true)]),
      );
    await c.opened();
    expect(c.replyWaiting.value, isFalse);
    expect(server.paths, [seenPath, listPath]);
    expect(store.values.containsKey(SuggestionsService.seenKey), isFalse);
  });

  test('opened with no connection: the dot clears all the same, and the '
      'server is told before the next list', () async {
    final c = await sentOne();
    server.answer(listPath, listed([item('s1', reply: 'Hello!')]));
    await c.refresh();
    expect(c.replyWaiting.value, isTrue);
    server.offline = true;
    await c.opened();
    expect(c.replyWaiting.value, isFalse);
    expect((await journal.suggestions()).single.seen, isTrue);
    server
      ..offline = false
      ..forget()
      ..answer(seenPath, noContent)
      ..answer(listPath, listed([item('s1', reply: 'Hello!', seen: true)]));
    await c.refresh();
    expect(server.paths, [seenPath, listPath]);
    expect(c.replyWaiting.value, isFalse);
  });

  test('the list on start: only for a Plus user who has sent one', () async {
    // Never sent: nothing asked.
    await client().load();
    expect(server.paths, isEmpty);
    final c = await sentOne();
    plusActive = false;
    await c.load();
    expect(server.paths, isEmpty, reason: 'not Plus now');
    plusActive = true;
    server.answer(listPath, listed([item('s1', reply: 'Hi!')]));
    final again = client();
    await again.load();
    expect(server.paths, [listPath]);
    expect(again.replyWaiting.value, isTrue);
  });

  test('a copy on the phone without its id (it stayed with the old phone) '
      'becomes read-only', () async {
    await journal.setSuggestions([
      Suggestion(id: 'old', body: 'From before.', createdAt: DateTime.utc(2026, 11, 1), reply: 'Hi', seen: false),
    ]);
    final c = client();
    await c.load();
    expect(c.items.value, isEmpty);
    expect(c.kept.value.single.id, 'old');
    expect(c.replyWaiting.value, isFalse, reason: 'no dot for a read-only copy');
    expect(server.paths, isEmpty);
  });

  test('delete with a connection: off the phone at once, and on the server', () async {
    final c = await sentOne();
    server.answer(deletePath, noContent);
    await c.delete('s1');
    expect(c.items.value, isEmpty);
    expect(await journal.suggestions(), isEmpty);
    expect(server.paths, [deletePath]);
    expect(jsonDecode(server.bodies.single!), {'id': 's1'});
    expect(store.values.containsKey(SuggestionsService.deletesKey), isFalse);
  });

  test('delete with no connection: off the phone, queued, never listed back, '
      'and sent at a later resume', () async {
    final c = await sentOne();
    server.answer(sendPath, created('s2', at: '2026-12-02T03:00:00Z'));
    await c.send('Another.', lang: 'en');
    server
      ..forget()
      ..offline = true;
    await c.delete('s1');
    expect([for (final s in c.items.value) s.id], ['s2']);
    expect(jsonDecode(store.values[SuggestionsService.deletesKey]!), ['s1']);
    // The list sends the queued delete first; still none: s1 stays away.
    server
      ..offline = false
      ..forget()
      ..answer(deletePath, const TipsResponse(500))
      ..answer(listPath, listed([item('s1'), item('s2', at: '2026-12-02T03:00:00Z')]));
    await c.refresh();
    expect(server.paths, [deletePath, listPath]);
    expect([for (final s in c.items.value) s.id], ['s2']);
    server
      ..forget()
      ..answer(deletePath, noContent);
    await c.resumePending();
    expect(server.paths, [deletePath]);
    expect(store.values.containsKey(SuggestionsService.deletesKey), isFalse);
  });

  test('Delete with Undo offered: hidden at once and marked on the phone, '
      'nothing sent; Undo puts it back, still nothing sent', () async {
    final c = await sentOne();
    final hidden = await c.hide('s1');
    expect(hidden?.id, 's1');
    expect(c.items.value, isEmpty);
    expect(await journal.suggestions(), isEmpty);
    expect(jsonDecode(store.values[SuggestionsService.hiddenKey]!), ['s1']);
    // A list while Undo shows doesn't bring it back.
    server.answer(listPath, listed([item('s1')]));
    await c.refresh();
    expect(c.items.value, isEmpty);
    server.forget();
    await c.putBack(hidden!);
    expect([for (final s in c.items.value) s.id], ['s1']);
    expect((await journal.suggestions()).single.id, 's1');
    expect(store.values.containsKey(SuggestionsService.hiddenKey), isFalse);
    await c.resumePending();
    expect(server.paths, isEmpty, reason: 'Undo sends nothing');
  });

  test('Undo unused: the hidden one deleted, exactly once', () async {
    final c = await sentOne();
    await c.hide('s1');
    server.answer(deletePath, noContent);
    await c.delete('s1');
    expect(server.paths, [deletePath]);
    expect(store.values.containsKey(SuggestionsService.hiddenKey), isFalse);
    expect(store.values.containsKey(SuggestionsService.deletesKey), isFalse);
    await c.delete('s1');
    expect(server.paths, [deletePath], reason: 'once only');
  });

  test('the app closed while Undo showed: at the next start the delete is '
      'sent, exactly once, and the suggestion is never shown again', () async {
    final c = await sentOne();
    await c.hide('s1');
    // A restart: a new client over the same phone (store and journal).
    plusActive = false;
    server.answer(deletePath, noContent);
    final again = client();
    await again.load();
    expect(server.paths, [deletePath]);
    expect(jsonDecode(server.bodies.single!), {'id': 's1'});
    expect(again.items.value, isEmpty);
    expect(await journal.suggestions(), isEmpty);
    expect(store.values.containsKey(SuggestionsService.hiddenKey), isFalse);
    expect(store.values.containsKey(SuggestionsService.deletesKey), isFalse);
    // And a later start sends nothing more.
    server.forget();
    await client().load();
    expect(server.paths, isEmpty);
  });

  test('the app closed while Undo showed, and no connection at the next '
      'start: queued, kept out of the list, sent later', () async {
    final c = await sentOne();
    await c.hide('s1');
    server.offline = true;
    plusActive = false;
    final again = client();
    await again.load();
    expect(jsonDecode(store.values[SuggestionsService.deletesKey]!), ['s1']);
    server
      ..offline = false
      ..forget()
      ..answer(deletePath, noContent)
      ..answer(listPath, listed([]));
    plusActive = true;
    await again.refresh();
    expect(server.paths, [deletePath, listPath]);
    expect(again.items.value, isEmpty);
  });

  test('Delete all with a connection: the id forgotten now, nothing left', () async {
    final c = await sentOne();
    server.answer(forgetPath, noContent);
    expect(await c.eraseBegin(), isNull);
    expect(server.paths, [forgetPath]);
    expect(server.bodies.single, '{}');
    expect(server.headers.single['Authorization'], 'Bearer access-1');
    expect(store.values, isEmpty);
    expect(c.items.value, isEmpty);
  });

  test('Delete all with no connection: the forget outlives the erase, and is '
      'sent at a later start; single deletes go with it', () async {
    final c = await sentOne();
    server.offline = true;
    await c.delete('s1');
    final pending = await c.eraseBegin();
    expect(pending, isNotNull);
    // The phone's secure storage erased, then handed back.
    await store.deleteAll();
    await c.eraseEnd(pending);
    expect(store.values.keys, [SuggestionsService.forgetKey]);
    server
      ..offline = false
      ..forget()
      ..answer(forgetPath, noContent);
    await c.resumePending();
    expect(server.paths, [forgetPath]);
    expect(store.values, isEmpty);
  });

  test('Delete all before any send: nothing to forget, nothing sent', () async {
    final c = client();
    expect(await c.eraseBegin(), isNull);
    await c.eraseEnd(null);
    expect(server.paths, isEmpty);
    expect(store.values, isEmpty);
  });

  test("turning pig tips off never touches the suggestions' id", () async {
    await sentOne();
    // What tips off removes: its own keys only.
    await store.delete(PigTipsService.sessionKey);
    await store.delete(PigTipsService.forgetKey);
    expect(store.values.keys, [SuggestionsService.sessionKey]);
  });
}
