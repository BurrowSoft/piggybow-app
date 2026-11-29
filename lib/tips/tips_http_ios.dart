// The pig tips client on iPhone: the same POSTs as IoTipsHttp, through
// Apple's URLSession (cupertino_http), so the app's one connection uses
// Apple's own TLS there. main.dart picks it with Platform.isIOS, which an
// iPhone build reads as a constant, so the other client isn't built in.

import 'dart:async';
import 'dart:convert';

import 'package:cupertino_http/cupertino_http.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http show AbortableRequest, Client, ClientException;

import 'tips_http.dart';

class CupertinoTipsHttp implements TipsHttp {
  /// A session kept in memory only: no cache, cookie or credential is
  /// written to the phone. Its own timeouts (a minute without data) are
  /// longer than any call's, so each call's [post] timeout comes first.
  CupertinoTipsHttp()
    : _client = CupertinoClient.fromSessionConfiguration(
        URLSessionConfiguration.ephemeralSessionConfiguration()
          ..cache = null
          ..httpShouldSetCookies = false,
      );

  /// The same client over [client] instead of URLSession, for tests.
  @visibleForTesting
  CupertinoTipsHttp.over(http.Client client) : _client = client;

  final http.Client _client;

  @override
  Future<TipsResponse> post(
    Uri url, {
    required Map<String, String> headers,
    String? body,
    required Duration timeout,
  }) async {
    final abort = Completer<void>();
    final request = http.AbortableRequest('POST', url, abortTrigger: abort.future)
      ..headers.addAll(headers);
    // A known length, never chunked: the most plain request there is.
    if (body != null) {
      request
        ..headers['content-type'] = 'application/json; charset=utf-8'
        ..bodyBytes = utf8.encode(body);
    }
    Future<TipsResponse> send() async {
      final response = await _client.send(request);
      final bytes = <int>[];
      await for (final chunk in response.stream) {
        bytes.addAll(chunk);
        // Leaving the loop stops the transfer.
        if (bytes.length > TipsHttp.maxBody) {
          throw http.ClientException('the answer is too long', url);
        }
      }
      return TipsResponse(
        response.statusCode,
        headers: {for (final h in response.headers.entries) h.key.toLowerCase(): h.value},
        body: utf8.decode(bytes, allowMalformed: true),
      );
    }

    try {
      return await send().timeout(timeout);
    } on TimeoutException {
      abort.complete();
      rethrow;
    }
  }
}
