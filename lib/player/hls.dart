import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../core/web.dart';
import '../youtube/models.dart';
import 'feed.dart';

/// Where one piece of a file starts, how long it is in bytes and in seconds.
class Piece {
  const Piece(this.offset, this.length, this.seconds);
  final int offset;
  final int length;
  final double seconds;
}

/// Reads the `sidx` box: the table of contents of an mp4 file. [at] is where the box starts in the file.
List<Piece> readIndex(Uint8List b, int at) {
  final d = ByteData.sublistView(b);
  if (b.length < 32 || String.fromCharCodes(b, 4, 8) != 'sidx') return const [];
  final size = d.getUint32(0), version = d.getUint8(8), scale = d.getUint32(16);
  var p = 20;
  int first;
  if (version == 0) {
    first = d.getUint32(p + 4);
    p += 8;
  } else {
    first = d.getUint64(p + 8);
    p += 16;
  }
  final n = d.getUint16(p + 2);
  p += 4;
  if (scale == 0 || b.length < p + n * 12) return const [];
  var offset = at + size + first;
  final out = <Piece>[];
  for (var i = 0; i < n; i++, p += 12) {
    final len = d.getUint32(p) & 0x7fffffff, dur = d.getUint32(p + 4);
    out.add(Piece(offset, len, dur / scale));
    offset += len;
  }
  return out;
}

String mediaPlaylist(String url, (int, int) init, List<Piece> pieces) {
  final longest = pieces.map((p) => p.seconds).fold(1.0, max).ceil();
  final b = StringBuffer(
    '#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:$longest\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-MAP:URI="$url",BYTERANGE="${init.$2 - init.$1 + 1}@${init.$1}"\n',
  );
  for (final p in pieces) {
    b.write('#EXTINF:${p.seconds.toStringAsFixed(5)},\n#EXT-X-BYTERANGE:${p.length}@${p.offset}\n$url\n');
  }
  b.write('#EXT-X-ENDLIST\n');
  return b.toString();
}

/// Apple's player only takes picture and sound in one address. This makes one out of two, on the device itself: a list of
/// contents that points at the two files. The files come from YouTube or from the device's own disk.
class LocalHls {
  LocalHls(this.web);
  final Web web;

  HttpServer? _server;
  final _texts = <String, String>{};
  final _files = <String, File>{};
  final _folders = <String, Directory>{};
  final _feeds = <String, Feed>{};
  final _relays = <String, String>{};
  static final _dice = Random.secure();

  Future<String> _base() async {
    var s = _server;
    if (s == null) {
      s = _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen(_serve, onError: (_) {});
    }
    return 'http://127.0.0.1:${s.port}';
  }

  String _key() => List.generate(20, (_) => _dice.nextInt(16).toRadixString(16)).join();

  Future<List<Piece>> _pieces(Format f, String agent) async {
    final (a, b) = f.index!;
    final u = Uri.parse(f.url);
    final Uint8List bytes;
    if (u.scheme == 'file') {
      final r = await File.fromUri(u).open();
      try {
        await r.setPosition(a);
        bytes = await r.read(b - a + 1);
      } finally {
        await r.close();
      }
    } else {
      bytes = (await web.send('GET', u, headers: {'User-Agent': agent, 'Range': 'bytes=$a-$b'})).bodyBytes;
    }
    return readIndex(bytes, a);
  }

  /// Where the server is. It runs on in the background, and iPhones close its door while they sleep.
  Future<String> _awake() async {
    if (_server != null && !await _alive()) {
      await _server!.close(force: true);
      _server = null;
    }
    return _base();
  }

  /// An address on this device for a file on YouTube, for a player that would ask YouTube for all of it at once.
  Future<Uri> feed(Feed f) async {
    final base = await _awake(), path = '/${_key()}/f.${f.mime.contains('webm') ? 'webm' : 'mp4'}';
    _feeds[path] = f;
    while (_feeds.length > 8) {
      _feeds.remove(_feeds.keys.first);
    }
    return Uri.parse('$base$path');
  }

  /// An address on this device for one of YouTube's lists. Everything in it comes through here too, because YouTube gives it only
  /// to the internet address that asked for the list, and a player may go out by another one.
  Future<Uri> relay(String url, {String agent = '', bool sound = false}) async {
    final base = await _awake(), key = _key();
    _relays[key] = agent;
    while (_relays.length > 8) {
      _relays.remove(_relays.keys.first);
    }
    return Uri.parse('$base${_link(key, url, sound ? 'a' : 'v', 'm3u8')}');
  }

  static String _link(String key, String url, String track, String end) =>
      '/$key/$track.$end?u=${base64Url.encode(utf8.encode(url))}';

  /// The same list, with addresses on this device.
  static String relayed(String list, Uri from, String key, String track) {
    final piece = list.contains('#EXT-X-MAP') ? 'mp4' : (track == 'a' ? 'aac' : 'ts');
    final out = <String>[];
    var isList = false;
    for (final l in list.split('\n').map((l) => l.trim())) {
      if (l.startsWith('#')) {
        isList = l.startsWith('#EXT-X-STREAM-INF');
        final to = l.startsWith('#EXT-X-MEDIA')
            ? (l.contains('TYPE=AUDIO') ? 'a' : 't', 'm3u8')
            : (track, l.startsWith('#EXT-X-MAP') ? 'mp4' : 'm3u8');
        out.add(
          l.replaceAllMapped(
            RegExp('URI="([^"]*)"'),
            (m) => 'URI="${_link(key, '${from.resolve(m[1]!)}', to.$1, to.$2)}"',
          ),
        );
      } else {
        out.add(l.isEmpty ? l : _link(key, '${from.resolve(l)}', track, isList ? 'm3u8' : piece));
        isList = false;
      }
    }
    return out.join('\n');
  }

  Future<bool> _relay(HttpRequest q) async {
    final m = RegExp(r'^/(\w+)/(\w)\.\w+$').firstMatch(q.uri.path), agent = _relays[m?[1]], r = q.response;
    if (m == null || agent == null) return false;
    final u = Uri.parse(utf8.decode(base64Url.decode(q.uri.queryParameters['u'] ?? '')));
    if (u.scheme != 'https' || !RegExp(r'(^|\.)(googlevideo|youtube)\.com$').hasMatch(u.host)) return false;
    final range = q.headers.value('range');
    final a = await web.send(
      'GET',
      u,
      // From the beginning to the end is the same as everything, and YouTube has something against the first.
      headers: {if (agent.isNotEmpty) 'User-Agent': agent, if (range != null && range != 'bytes=0-') 'Range': range},
    );
    r.statusCode = a.statusCode;
    if (String.fromCharCodes(a.bodyBytes.take(7)) == '#EXTM3U') {
      r.headers.set('Content-Type', 'application/vnd.apple.mpegurl');
      r.write(relayed(utf8.decode(a.bodyBytes), u, m[1]!, m[2]!));
      return true;
    }
    for (final h in const ['content-type', 'content-range']) {
      if (a.headers[h] case final v?) r.headers.set(h, v);
    }
    r.contentLength = a.bodyBytes.length;
    r.add(a.bodyBytes);
    return true;
  }

  /// An address for a video that lies in a folder in many small pieces.
  Future<Uri> openFolder(Directory d) async {
    final base = await _awake(), key = _key();
    _folders[key] = d;
    return Uri.parse('$base/$key/all.m3u8');
  }

  /// An address for the player, or null when these two files can't be put together this way. Without a picture it is only the sound.
  Future<Uri?> open(Format? picture, Format sound, {String agent = ''}) async {
    final both = [?picture, sound];
    if (both.any((f) => f.init == null || f.index == null || f.mime.contains('webm'))) return null;
    final lists = await Future.wait([for (final f in both) _pieces(f, agent)]);
    if (lists.any((l) => l.isEmpty)) return null;
    final base = await _awake(), key = _key();
    String where(Format f, String name) {
      if (!f.url.startsWith('file:')) return f.url;
      _files['/$key/$name.mp4'] = File.fromUri(Uri.parse(f.url));
      return '$base/$key/$name.mp4';
    }

    _texts['/$key/a.m3u8'] = mediaPlaylist(where(sound, 'a'), sound.init!, lists.last);
    if (picture == null) return Uri.parse('$base/$key/a.m3u8');
    _texts['/$key/v.m3u8'] = mediaPlaylist(where(picture, 'v'), picture.init!, lists.first);
    _texts['/$key/all.m3u8'] =
        '#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-INDEPENDENT-SEGMENTS\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Original",DEFAULT=YES,AUTOSELECT=YES,URI="a.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=${picture.bitrate + sound.bitrate + 1000},CODECS="${picture.codec},${sound.codec}",RESOLUTION=${picture.width}x${picture.height}${picture.fps > 0 ? ',FRAME-RATE=${picture.fps}' : ''},AUDIO="a"\nv.m3u8\n';
    while (_texts.length > 18) {
      _texts.remove(_texts.keys.first);
    }
    return Uri.parse('$base/$key/all.m3u8');
  }

  Future<bool> _alive() async {
    try {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, _server!.port, timeout: const Duration(seconds: 1));
      s.destroy();
      return true;
    } on SocketException {
      return false;
    }
  }

  File? _inFolder(String path) {
    final m = RegExp(r'^/(\w+)/([\w-]+\.\w+)$').firstMatch(path), d = m == null ? null : _folders[m[1]];
    return d == null ? null : File('${d.path}/${m![2]}');
  }

  Future<void> _serve(HttpRequest q) async {
    final r = q.response;
    try {
      final text = _texts[q.uri.path], file = _files[q.uri.path] ?? _inFolder(q.uri.path), feed = _feeds[q.uri.path];
      if (text != null || file != null && file.path.endsWith('.m3u8') && file.existsSync()) {
        r.headers.set('Content-Type', 'application/vnd.apple.mpegurl');
        r.write(text ?? await file!.readAsString());
      } else if (feed != null || file != null && file.existsSync()) {
        final size = await feed?.length() ?? file!.lengthSync();
        r.headers
          ..set(
            'Content-Type',
            feed?.mime.split(';').first ??
                switch (file!.path.split('.').last) {
                  'ts' => 'video/mp2t',
                  'aac' => 'audio/aac',
                  _ => 'video/mp4',
                },
          )
          ..set('Accept-Ranges', 'bytes');
        final m = RegExp(r'bytes=(\d*)-(\d*)').firstMatch(q.headers.value('range') ?? '');
        var a = 0, b = size - 1;
        if (m != null) {
          a = int.tryParse(m[1]!) ?? 0;
          b = min(int.tryParse(m[2]!) ?? b, b);
          if (a > b) {
            r.statusCode = 416;
            r.headers.set('Content-Range', 'bytes */$size');
            return;
          }
          r.statusCode = 206;
          r.headers.set('Content-Range', 'bytes $a-$b/$size');
        }
        r.contentLength = b - a + 1;
        r.bufferOutput = false;
        if (q.method != 'HEAD') await r.addStream(feed?.read(a, b) ?? file!.openRead(a, b + 1));
      } else if (!await _relay(q)) {
        r.statusCode = 404;
      }
    } on Object {
      // The player went away in the middle. It asks again when it needs to.
    } finally {
      await r.close().catchError((_) {});
    }
  }

  Future<void> close() async => _server?.close(force: true);
}

/// One kind of a video out of YouTube's own list: where its picture is, and where the voice that belongs to it.
class HlsPick {
  const HlsPick({this.picture, this.sound, required this.height, this.facts = const {}, this.bandwidth = 0});
  final String? picture;
  final String? sound;
  final int height;

  /// What the list says about the picture, to write it down again.
  final Map<String, String> facts;
  final int bandwidth;

  /// The list that belongs to the two tracks once they lie in a folder.
  String get text {
    if (picture == null) return '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=140000,CODECS="mp4a.40.2"\na.m3u8\n';
    final say = [
      'BANDWIDTH=$bandwidth',
      if (facts['CODECS'] case final c?) 'CODECS="$c"',
      if (facts['RESOLUTION'] case final r?) 'RESOLUTION=$r',
      if (facts['FRAME-RATE'] case final f?) 'FRAME-RATE=$f',
      if (sound != null) 'AUDIO="a"',
    ].join(',');
    return '#EXTM3U\n#EXT-X-VERSION:6\n#EXT-X-INDEPENDENT-SEGMENTS\n'
        '${sound == null ? '' : '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Original",DEFAULT=YES,AUTOSELECT=YES,URI="a.m3u8"\n'}'
        '#EXT-X-STREAM-INF:$say\nv.m3u8\n';
  }
}

Map<String, String> _facts(String line) => {
  for (final m in RegExp(r'([A-Z0-9-]+)=("[^"]*"|[^,]*)').allMatches(line.substring(line.indexOf(':') + 1)))
    m[1]!: m[2]!.replaceAll('"', ''),
};

/// The best kind that is not taller than [height], or only the voice when that is 0. The voice is the one it was made with.
HlsPick? pickHls(String list, int height, {List<String> codecs = const ['avc1', 'vp09']}) {
  final lines = list.split('\n').map((l) => l.trim()).toList();
  final voices = <String, List<Map<String, String>>>{};
  final all = <HlsPick>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.startsWith('#EXT-X-MEDIA:')) {
      final f = _facts(l);
      if (f['TYPE'] == 'AUDIO' && f['URI'] != null) (voices[f['GROUP-ID'] ?? ''] ??= []).add(f);
    } else if (l.startsWith('#EXT-X-STREAM-INF:') && i + 1 < lines.length) {
      final f = _facts(l), wh = (f['RESOLUTION'] ?? '0x0').split('x').map((n) => int.tryParse(n) ?? 0).toList();
      final track = f['YT-EXT-AUDIO-CONTENT-ID'];
      if (track != null && track.contains('.') && !track.endsWith('.4')) continue;
      if ((f['VIDEO-RANGE'] ?? 'SDR') != 'SDR') continue;
      all.add(
        HlsPick(
          picture: lines[i + 1],
          sound: f['AUDIO'],
          height: rung(wh.first, wh.last),
          facts: f,
          bandwidth: int.tryParse(f['BANDWIDTH'] ?? '') ?? 0,
        ),
      );
    }
  }
  String? voice(String? group) {
    final v = voices[group] ?? const [];
    if (v.isEmpty) return null;
    return (v.where((f) => (f['NAME'] ?? '').toLowerCase().contains('original')).firstOrNull ??
        v.where((f) => f['DEFAULT'] == 'YES').firstOrNull ??
        v.first)['URI'];
  }

  if (height == 0) {
    final by = [...all]..sort((a, b) => b.bandwidth - a.bandwidth);
    final u = by.map((p) => voice(p.sound)).nonNulls.firstOrNull;
    return u == null ? null : HlsPick(sound: u, height: 0);
  }
  int kind(HlsPick p) => codecs.indexWhere((p.facts['CODECS'] ?? '').startsWith);
  final can = all.where((p) => p.height > 0 && kind(p) >= 0).toList();
  if (can.isEmpty) return null;
  final fits = can.where((p) => p.height <= height).map((p) => p.height);
  final best = fits.isEmpty ? can.map((p) => p.height).reduce(min) : fits.reduce(max);
  final p =
      (can.where((p) => p.height == best).toList()
            ..sort((a, b) => kind(a) != kind(b) ? kind(a) - kind(b) : b.bandwidth - a.bandwidth))
          .first;
  return HlsPick(picture: p.picture, sound: voice(p.sound), height: best, facts: p.facts, bandwidth: p.bandwidth);
}

/// The list of one track, with names of files on this device in place of the addresses.
({String text, List<({String url, String name})> pieces}) atHome(String list, String track) {
  final pieces = <({String url, String name})>[];
  final out = <String>[];
  final end = list.contains('#EXT-X-MAP') ? 'mp4' : (track == 'a' ? 'aac' : 'ts');
  String keep(String url) {
    final name = '$track${pieces.length}.$end';
    pieces.add((url: url, name: name));
    return name;
  }

  for (final l in list.split('\n').map((l) => l.trim())) {
    if (l.isEmpty) continue;
    if (l.startsWith('#EXT-X-BYTERANGE') || l.startsWith('#EXT-X-KEY'))
      throw const FormatException('another kind of list');
    if (l.startsWith('#EXT-X-MAP')) {
      out.add('#EXT-X-MAP:URI="${keep(_facts(l)['URI']!)}"');
    } else {
      out.add(l.startsWith('#') ? l : keep(l));
    }
  }
  return (text: '${out.join('\n')}\n', pieces: pieces);
}
