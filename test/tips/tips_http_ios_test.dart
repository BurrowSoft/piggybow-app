import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggybow/tips/tips_http.dart';
import 'package:piggybow/tips/tips_http_ios.dart';

/// The iPhone client over a mock instead of URLSession: what it sends, what
/// it reads back, its cap and its timeout. Nothing leaves the test.
void main() {
  final url = Uri.parse('https://example.supabase.co/functions/v1/pig-tip');
  const enough = Duration(seconds: 5);

  test('a POST with the headers and a JSON body, its length in bytes; the '
      'status, the headers (lower-case names) and the body back', () async {
    late http.Request sent;
    final client = CupertinoTipsHttp.over(
      MockClient((request) async {
        sent = request;
        return http.Response(
          '{"tip":"A calm week."}',
          200,
          headers: {'X-Tip-Why': 'none', 'content-type': 'application/json'},
        );
      }),
    );
    const body = '{"note":"café"}';
    final res = await client.post(
      url,
      headers: {'apikey': 'key', 'Authorization': 'Bearer token'},
      body: body,
      timeout: enough,
    );
    expect(sent.method, 'POST');
    expect(sent.url, url);
    expect(sent.headers['apikey'], 'key');
    expect(sent.headers['authorization'], 'Bearer token');
    expect(sent.headers['content-type'], 'application/json; charset=utf-8');
    expect(utf8.decode(sent.bodyBytes), body);
    expect(sent.contentLength, utf8.encode(body).length);
    expect(res.status, 200);
    expect(res.headers['x-tip-why'], 'none');
    expect(res.headers.containsKey('X-Tip-Why'), isFalse);
    expect(res.body, '{"tip":"A calm week."}');
  });

  test('no body: a POST of length 0, with no content type', () async {
    late http.Request sent;
    final client = CupertinoTipsHttp.over(
      MockClient((request) async {
        sent = request;
        return http.Response('', 204);
      }),
    );
    final res = await client.post(url, headers: {'apikey': 'key'}, timeout: enough);
    expect(sent.method, 'POST');
    expect(sent.contentLength, 0);
    expect(sent.headers.containsKey('content-type'), isFalse);
    expect(res.status, 204);
    expect(res.body, isEmpty);
  });

  test('any status is an answer', () async {
    final client = CupertinoTipsHttp.over(
      MockClient((request) async => http.Response('{"error":"no"}', 503)),
    );
    final res = await client.post(url, headers: const {}, body: '{}', timeout: enough);
    expect(res.status, 503);
    expect(res.body, '{"error":"no"}');
  });

  test('an answer past 64 KB is no answer, and the transfer stops', () async {
    var given = 0;
    var stopped = false;
    Stream<List<int>> endless() async* {
      try {
        while (true) {
          given += 1024;
          yield List<int>.filled(1024, 0x61);
        }
      } finally {
        stopped = true;
      }
    }

    final client = CupertinoTipsHttp.over(
      MockClient.streaming((request, body) async => http.StreamedResponse(endless(), 200)),
    );
    await expectLater(
      client.post(url, headers: const {}, body: '{}', timeout: enough),
      throwsA(isA<http.ClientException>()),
    );
    expect(stopped, isTrue);
    expect(given, lessThanOrEqualTo(TipsHttp.maxBody + 2 * 1024));
  });

  test('exactly 64 KB is still an answer', () async {
    final client = CupertinoTipsHttp.over(
      MockClient((request) async => http.Response('a' * TipsHttp.maxBody, 200)),
    );
    final res = await client.post(url, headers: const {}, body: '{}', timeout: enough);
    expect(res.body.length, TipsHttp.maxBody);
  });

  test('no answer in time: a TimeoutException, and the request is aborted', () async {
    final aborted = Completer<void>();
    final client = CupertinoTipsHttp.over(
      MockClient.streaming((request, body) {
        unawaited((request as http.Abortable).abortTrigger!.then((_) => aborted.complete()));
        return Completer<http.StreamedResponse>().future;
      }),
    );
    await expectLater(
      client.post(url, headers: const {}, body: '{}', timeout: const Duration(milliseconds: 50)),
      throwsA(isA<TimeoutException>()),
    );
    await aborted.future.timeout(const Duration(seconds: 2));
  });

  test('an answer in time is never aborted', () async {
    Future<void>? trigger;
    final client = CupertinoTipsHttp.over(
      MockClient.streaming((request, body) async {
        trigger = (request as http.Abortable).abortTrigger;
        return http.StreamedResponse(Stream.value(utf8.encode('{}')), 200);
      }),
    );
    final res = await client.post(url, headers: const {}, body: '{}', timeout: enough);
    expect(res.status, 200);
    var fired = false;
    unawaited(trigger!.then((_) => fired = true));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(fired, isFalse);
  });
}
