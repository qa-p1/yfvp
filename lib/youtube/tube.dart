import 'dart:math';

import '../core/failure.dart';
import '../core/json.dart';
import '../core/web.dart';
import 'clients.dart';

/// Asks YouTube and gets its answer. One instance for the whole app, so all questions keep the same short pauses.
class Tube {
  Tube(this.web, {this.clients = const Clients(), this.country = 'US'});

  final Web web;
  Clients clients;
  String country;

  /// A name YouTube gives a visitor who is not signed in. It is kept only while the app is open.
  final _visitor = <String, String>{};

  /// After "too many questions" nothing is asked until then, so it doesn't get worse.
  DateTime? restUntil;
  int _rests = 0;

  bool get resting => restUntil?.isAfter(DateTime.now()) ?? false;

  void rest() {
    _rests = min(_rests + 1, 6);
    restUntil = DateTime.now().add(Duration(seconds: 10 * (1 << _rests)));
  }

  static final _dice = Random.secure();
  static const _letters = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';
  static String nonce(int n) =>
      String.fromCharCodes([for (var i = 0; i < n; i++) _letters.codeUnitAt(_dice.nextInt(64))]);

  Future<J> ask(
    String what,
    J body, {
    Client? as,
    String? token,
    String host = 'www.youtube.com',
    Map<String, String> query = const {},
  }) async {
    final c = as ?? clients.web;
    if (resting) throw Failure('YouTube wants a short break.', why: 'until $restUntil', kind: Trouble.breather);
    try {
      final j = await web.postJson(
        Uri.https(host, '/youtubei/v1/$what', {'prettyPrint': 'false', ...query}),
        {
          'context': {
            'client': c.context(visitor: token == null ? _visitor[c.name] : null, country: country),
            'request': {'internalExperimentFlags': <Object>[], 'useSsl': true},
            'user': {'lockedSafetyMode': false},
          },
          ...body,
        },
        headers: {
          'User-Agent': c.agent,
          'X-YouTube-Client-Name': c.id,
          'X-YouTube-Client-Version': c.version,
          if (c.name == 'WEB') ...{
            'Origin': 'https://www.youtube.com',
            'Referer': 'https://www.youtube.com/',
            'Cookie': 'SOCS=CAE=',
          },
          if (_visitor[c.name] case final v? when token == null) 'X-Goog-Visitor-Id': v,
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      final v = asStr(dig(j, ['responseContext', 'visitorData']));
      if (v != null && token == null) _visitor.putIfAbsent(c.name, () => v);
      _rests = 0;
      return j;
    } on Failure catch (e) {
      if (e.kind == Trouble.breather) rest();
      rethrow;
    }
  }

  /// The player only answers well to a visitor it has met.
  Future<J> player(String id, Client c) async {
    if (!_visitor.containsKey(c.name)) {
      try {
        await ask('visitor_id', {}, as: c);
      } on Failure catch (e) {
        if (e.kind != Trouble.other) rethrow;
      }
    }
    return ask(
      'player',
      {'videoId': id, 'cpn': nonce(16), 'contentCheckOk': true, 'racyCheckOk': true},
      as: c,
      host: 'youtubei.googleapis.com',
      query: {'t': nonce(12), 'id': id},
    );
  }

  /// A new visitor, when the old one was refused.
  void forgetVisitor() => _visitor.clear();
}
