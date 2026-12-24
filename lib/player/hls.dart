import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../core/web.dart';
import '../youtube/models.dart';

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

  /// An address for the player, or null when these two files can't be put together this way.
  Future<Uri?> open(Format picture, Format sound, {String agent = ''}) async {
    if ([picture, sound].any((f) => f.init == null || f.index == null || f.mime.contains('webm'))) return null;
    final lists = await Future.wait([_pieces(picture, agent), _pieces(sound, agent)]);
    if (lists.any((l) => l.isEmpty)) return null;
    // The server runs on in the background, and iPhones close its door while they sleep.
    if (_server != null && !await _alive()) {
      await _server!.close(force: true);
      _server = null;
    }
    final base = await _base(), key = _key();
    String where(Format f, String name) {
      if (!f.url.startsWith('file:')) return f.url;
      _files['/$key/$name.mp4'] = File.fromUri(Uri.parse(f.url));
      return '$base/$key/$name.mp4';
    }

    _texts['/$key/v.m3u8'] = mediaPlaylist(where(picture, 'v'), picture.init!, lists[0]);
    _texts['/$key/a.m3u8'] = mediaPlaylist(where(sound, 'a'), sound.init!, lists[1]);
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

  Future<void> _serve(HttpRequest q) async {
    final r = q.response;
    try {
      final text = _texts[q.uri.path], file = _files[q.uri.path];
      if (text != null) {
        r.headers.set('Content-Type', 'application/vnd.apple.mpegurl');
        r.write(text);
      } else if (file != null && file.existsSync()) {
        final size = file.lengthSync();
        r.headers
          ..set('Content-Type', 'video/mp4')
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
        if (q.method != 'HEAD') await r.addStream(file.openRead(a, b + 1));
      } else {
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
