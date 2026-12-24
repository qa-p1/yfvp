import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'failure.dart';
import 'json.dart';
import 'net_log.dart';

/// The only door to the internet. It writes every address into [log].
class Web {
  Web({http.Client? client, NetLog? log}) : _http = client ?? http.Client(), log = log ?? NetLog();

  final http.Client _http;
  final NetLog log;
  static const _wait = Duration(seconds: 20);

  Future<http.Response> send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    int tries = 3,
  }) async {
    for (var n = 1; ; n++) {
      log.add(uri);
      try {
        final req = http.Request(method, uri)..headers.addAll(headers ?? const {});
        if (body is List<int>) {
          req.bodyBytes = body;
        } else if (body is String) {
          req.body = body;
        } else if (body != null) {
          req.body = jsonEncode(body);
        }
        final res = await http.Response.fromStream(await _http.send(req)).timeout(_wait);
        if (res.statusCode >= 500 && n < tries) {
          await Future<void>.delayed(Duration(milliseconds: 400 * n * n));
          continue;
        }
        return res;
      } on SocketException catch (e) {
        if (n >= tries) throw Failure(Failure.offline.say, why: e.message, kind: Trouble.offline);
      } on http.ClientException catch (e) {
        if (n >= tries) throw Failure(Failure.offline.say, why: e.message, kind: Trouble.offline);
      } on TimeoutException {
        if (n >= tries) throw const Failure('The internet is very slow right now.', kind: Trouble.offline);
      }
      await Future<void>.delayed(Duration(milliseconds: 400 * n * n));
    }
  }

  Future<Object?> getJson(Uri uri, {Map<String, String>? headers}) async {
    final res = await send('GET', uri, headers: headers);
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw Failure('That did not work.', why: '${uri.host} ${res.statusCode}');
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  Future<J> postJson(Uri uri, Object body, {Map<String, String>? headers}) async {
    final res = await send('POST', uri, headers: {'Content-Type': 'application/json', ...?headers}, body: body);
    Object? j;
    try {
      j = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      j = null;
    }
    if (res.statusCode == 429 || (res.statusCode == 403 && j == null)) {
      throw Failure('YouTube wants a short break.', why: '${uri.path} ${res.statusCode}', kind: Trouble.breather);
    }
    // The sign-in answers with 4xx and a reason in the body, so whoever asked reads it.
    if (res.statusCode >= 400 && asMap(j)?['error'] is! String) {
      throw Failure('YouTube did not understand that.', why: '${uri.path} ${res.statusCode}');
    }
    return asMap(j) ?? (throw Failure('YouTube did not understand that.', why: '${uri.path}: not JSON'));
  }

  void close() => _http.close();
}
