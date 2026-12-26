import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../core/failure.dart';
import '../core/web.dart';

/// A file on YouTube, handed on in small pieces. YouTube lets nobody take a whole file in one go: a player that asks for all
/// of it gets a trickle, or nothing. Asked for a piece at a time it is quick, so this asks that way for a player that can't.
class Feed {
  Feed(this.web, this.url, {required this.agent, this.size, this.mime = 'video/mp4', this.renew});

  final Web web;
  String agent;
  final String mime;
  String url;
  int? size;

  /// A new address for the same file, when YouTube no longer takes this one.
  final Future<({String url, String agent})?> Function()? renew;
  Future<({String url, String agent})?>? _renewing;

  static const first = 256 << 10, least = 128 << 10, most = 4 << 20;

  /// As large as this internet carries in about a second. The next reader starts from what this one learned.
  int _good = 1 << 20;

  static final _total = RegExp(r'/(\d+)$');

  /// The first piece, kept from [begin] for the player.
  Uint8List? _head;

  /// Asks for the first piece, before a player hears of this file. YouTube refuses some files to some, and here that is known
  /// at once and can be answered with another address.
  Future<void> begin() async => _head = await _piece(0, first - 1, last: true);

  Future<Uint8List> _piece(int from, int to, {bool last = false}) async {
    for (var again = last; ; again = true) {
      final asked = url;
      final r = await web.send(
        'GET',
        Uri.parse(asked),
        headers: {if (agent.isNotEmpty) 'User-Agent': agent, 'Range': 'bytes=$from-$to'},
      );
      if (r.statusCode == 206 && r.bodyBytes.isNotEmpty) {
        size ??= int.tryParse(_total.firstMatch(r.headers['content-range'] ?? '')?[1] ?? '');
        return r.bodyBytes;
      }
      // One new address for everybody who is waiting, and only one try with it.
      if (again || renew == null) throw Failure('YouTube broke it off.', why: '${r.statusCode} at $from');
      if (url == asked) {
        final u = await (_renewing ??= renew!().whenComplete(() => _renewing = null));
        if (u == null) throw Failure('YouTube broke it off.', why: '${r.statusCode} at $from');
        url = u.url;
        agent = u.agent;
      }
    }
  }

  /// How long the file is. Asks for its beginning when nobody has said it yet.
  Future<int> length() async {
    if (size == null) await _piece(0, 1);
    return size ?? (throw const Failure('YouTube broke it off.', why: 'no length'));
  }

  /// The bytes from [from] up to and with [to]. While one piece is on its way to the player, the next one is already coming.
  Stream<Uint8List> read(int from, int to) async* {
    var piece = first, at = from;
    final waiting = <Future<Uint8List>>[], head = _head;
    if (head != null && from < head.length && from <= to) {
      at = min(head.length, to + 1);
      yield Uint8List.sublistView(head, from, at);
    }
    Future<Uint8List> ask() {
      final a = at, b = min(at + piece, to + 1) - 1, since = Stopwatch()..start();
      at = b + 1;
      piece = min(piece * 2, _good);
      final f = _piece(a, b).then((bytes) {
        final ms = since.elapsedMilliseconds, want = b - a + 1;
        if (want >= least) _good = (bytes.length * 1000 ~/ max(ms, 50)).clamp(least, most);
        // Fewer bytes than asked for would shift everything after them.
        if (bytes.length != want) throw Failure('YouTube broke it off.', why: '${bytes.length} of $want at $a');
        return bytes;
      });
      // The player may be gone before anybody looks at this one.
      f.ignore();
      return f;
    }

    while (waiting.isNotEmpty || at <= to) {
      while (waiting.length < 2 && at <= to) {
        waiting.add(ask());
      }
      yield await waiting.removeAt(0);
    }
  }
}
