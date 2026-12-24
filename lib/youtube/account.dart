import 'dart:async';
import 'dart:convert';

import '../core/failure.dart';
import '../core/json.dart';
import 'models.dart';
import 'parse.dart';
import 'tube.dart';

/// What a person types on Google's own page to let the app in.
class Code {
  const Code({required this.text, required this.page, required this.device, required this.every, required this.until});
  final String text;
  final Uri page;
  final String device;
  final Duration every;
  final DateTime until;
}

/// Signing in the way televisions do. The app shows a short code, the person opens Google's page in their browser, signs in
/// there and types it. The app never sees a password, only gets a key, and Google can take that key away at any time.
class Account {
  Account(this.tube, {required this.read, required this.write});
  final Tube tube;

  /// The device's own safe: Keychain on iPhone and Mac, Keystore on Android, and so on.
  final Future<String?> Function() read;
  final Future<void> Function(String? value) write;

  J? _keys;
  bool get signedIn => _keys?['refresh_token'] is String;

  Future<void> load() async {
    final s = await read();
    if (s == null) return;
    try {
      _keys = asMap(jsonDecode(s));
    } on FormatException {
      _keys = null;
    }
  }

  static const _tvAgent = 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version';

  /// The television's name at Google stands in YouTube's own television page. It is read from there, so it is always the current one.
  Future<(String, String)> _who() async {
    final html = await tube.web.send(
      'GET',
      Uri.https('www.youtube.com', '/tv'),
      headers: {'User-Agent': _tvAgent, 'Referer': 'https://www.youtube.com/tv', 'Accept-Language': 'en-US'},
    );
    final src = RegExp(r'<script\s+id="base-js"\s+src="([^"]+)"').firstMatch(html.body)?[1];
    if (src == null)
      throw Failure(
        'The sign-in does not work right now.',
        why: 'no script in /tv, ${html.statusCode}',
        kind: Trouble.signIn,
      );
    final js = await tube.web.send(
      'GET',
      Uri.https('www.youtube.com', '/tv').resolve(src),
      headers: {'User-Agent': _tvAgent},
    );
    return readTvName(js.body) ??
        (throw const Failure(
          'The sign-in does not work right now.',
          why: 'no name in the script',
          kind: Trouble.signIn,
        ));
  }

  static (String, String)? readTvName(String js) {
    final m = RegExp(r'clientId:"([^"]+)",[^"]*?:"([^"]+)"').firstMatch(js);
    return m == null ? null : (m[1]!, m[2]!);
  }

  Uri _google(String path) => Uri.https('www.youtube.com', '/o/oauth2$path');
  (String, String)? _name;

  Future<Code> begin() async {
    final (id, _) = _name = await _who();
    final j = await tube.web.postJson(_google('/device/code'), {
      'client_id': id,
      'scope': 'http://gdata.youtube.com https://www.googleapis.com/auth/youtube',
      'device_id': Tube.nonce(32),
      'device_model': 'ytlr::',
    });
    final text = asStr(j['user_code']), device = asStr(j['device_code']);
    if (text == null || device == null)
      throw Failure('Google did not give a code.', why: '${j['error']}', kind: Trouble.signIn);
    final page = Uri.tryParse(asStr(j['verification_url']) ?? asStr(j['verification_uri']) ?? '');
    return Code(
      text: text,
      page:
          page != null &&
              page.scheme == 'https' &&
              (page.host == 'google.com' ||
                  page.host.endsWith('.google.com') ||
                  page.host.endsWith('youtube.com') ||
                  page.host == 'yt.be')
          ? page
          : Uri.https('www.google.com', '/device'),
      device: device,
      every: Duration(seconds: asInt(j['interval']) ?? 5),
      until: DateTime.now().add(Duration(seconds: asInt(j['expires_in']) ?? 1800)),
    );
  }

  /// Waits until the person said yes. False when they said no or the code ran out.
  Future<bool> wait(Code c, {required bool Function() stopped}) async {
    var pause = c.every;
    while (DateTime.now().isBefore(c.until)) {
      await Future<void>.delayed(pause);
      if (stopped()) return false;
      final J j;
      try {
        j = await tube.web.postJson(_google('/token'), {
          'client_id': _name!.$1,
          'client_secret': _name!.$2,
          'code': c.device,
          'grant_type': 'http://oauth.net/grant_type/device/1.0',
        });
      } on Failure catch (e) {
        // The person is in the browser now, and the phone lets go of the connection. That is no answer.
        if (e.kind == Trouble.offline) continue;
        rethrow;
      }
      switch (j['error']) {
        case null when j['refresh_token'] is String:
          await _keep(j);
          return true;
        case 'authorization_pending':
          continue;
        case 'slow_down':
          pause += const Duration(seconds: 5);
        default:
          return false;
      }
    }
    return false;
  }

  Future<void> _keep(J j) async {
    _keys = {
      ...?_keys,
      for (final k in ['access_token', 'refresh_token'])
        if (j[k] is String) k: j[k],
      'until': DateTime.now().add(Duration(seconds: (asInt(j['expires_in']) ?? 3600) - 120)).millisecondsSinceEpoch,
      if (_name != null) ...{'id': _name!.$1, 'secret': _name!.$2},
    };
    await write(jsonEncode(_keys));
  }

  Future<String>? _renewing;
  Future<String> _token() {
    final k = _keys;
    if (k == null) throw const Failure('You are not signed in.', kind: Trouble.signIn);
    if (k['access_token'] is String && (asInt(k['until']) ?? 0) > DateTime.now().millisecondsSinceEpoch)
      return Future.value(k['access_token']! as String);
    return _renewing ??= () async {
      final j = await tube.web.postJson(_google('/token'), {
        'client_id': k['id'],
        'client_secret': k['secret'],
        'refresh_token': k['refresh_token'],
        'grant_type': 'refresh_token',
      });
      if (j['access_token'] is! String) {
        await _drop();
        throw Failure(
          'Google ended the sign-in. Sign in again if you want your feed.',
          why: '${j['error']}',
          kind: Trouble.signIn,
        );
      }
      await _keep(j);
      return j['access_token']! as String;
    }().whenComplete(() => _renewing = null);
  }

  Future<void> _drop() async {
    _keys = null;
    await write(null);
  }

  /// Gives the key back to Google, so it opens nothing any more, and forgets it here even when that fails.
  Future<void> leave() async {
    final t = asStr(_keys?['refresh_token']);
    await _drop();
    if (t == null) return;
    try {
      await tube.web.send('POST', _google('/revoke').replace(queryParameters: {'token': t}), tries: 2);
    } on Failure {
      // Without internet Google keeps it on the list of apps. The page says where to remove it by hand.
    }
  }

  Future<J> _ask(String what, J body) async => tube.ask(what, body, as: tube.clients.tv, token: await _token());

  Future<Page> _browse(String id, String? next) async =>
      readTv(await _ask('browse', next == null ? {'browseId': id} : {'continuation': next}));

  /// The real home feed of the account.
  Future<Page> home([String? next]) => _browse('FEwhat_to_watch', next);

  Future<Page> newest([String? next]) => _browse('FEsubscriptions', next);

  Future<Page> history([String? next]) => _browse('FEhistory', next);

  Future<Page> later([String? next]) => _browse('VLWL', next);

  Future<Page> liked([String? next]) => _browse('VLLL', next);

  /// All channels the account follows. They stand in one answer, as the tabs beside the new videos.
  Future<List<Channel>> channels() async => readFollowed(await _ask('browse', {'browseId': 'FEsubscriptions'}));

  Future<void> vote(String id, int vote) => _ask(
    switch (vote) {
      > 0 => 'like/like',
      < 0 => 'like/dislike',
      _ => 'like/removelike',
    },
    {
      'target': {'videoId': id},
    },
  );

  Future<void> follow(String channelId, bool on) => _ask(on ? 'subscription/subscribe' : 'subscription/unsubscribe', {
    'channelIds': [channelId],
  });

  Future<void> keepLater(String id, bool on) => _ask('browse/edit_playlist', {
    'playlistId': 'WL',
    'actions': [
      on
          ? {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': id}
          : {'action': 'ACTION_REMOVE_VIDEO_BY_VIDEO_ID', 'removedVideoId': id},
    ],
  });

  /// Tells YouTube that the video was watched, so its feed keeps learning. Only when the person turned that on.
  Future<void> watched(String id, {required double seconds, required double length}) async {
    final j = await _ask('player', {'videoId': id, 'contentCheckOk': true, 'racyCheckOk': true});
    final cpn = Tube.nonce(16), token = await _token();
    for (final (key, more) in [
      ('videostatsPlaybackUrl', const <String, String>{}),
      (
        'videostatsWatchtimeUrl',
        {
          'st': '0',
          'et': seconds.toStringAsFixed(1),
          'cmt': seconds.toStringAsFixed(1),
          'len': length.toStringAsFixed(1),
          'final': '1',
        },
      ),
    ]) {
      final u = Uri.tryParse(asStr(dig(j, ['playbackTracking', key, 'baseUrl'])) ?? '');
      if (u == null) return;
      await tube.web.send(
        'GET',
        Uri.https('www.youtube.com', u.path, {...u.queryParameters, 'ver': '2', 'c': 'TVHTML5', 'cpn': cpn, ...more}),
        headers: {'User-Agent': tube.clients.tv.agent, 'Authorization': 'Bearer $token'},
      );
    }
  }
}
