import '../core/failure.dart';
import '../core/json.dart';
import 'clients.dart';
import 'models.dart';
import 'parse.dart';
import 'tube.dart';

/// Turns a video into something to play. It asks only for the video that was tapped and, near the end, for the next one:
/// scrolling through a hundred videos asks for none of them.
class Resolver {
  Resolver(this.tube);
  final Tube tube;

  final _ready = <String, Stream>{};
  final _asking = <String, Future<Stream>>{};
  final _refused = <String, DateTime>{};

  Future<Stream> resolve(String id) {
    final r = _ready[id];
    if (r != null && r.until.isAfter(DateTime.now())) return Future.value(r);
    return _asking[id] ??= _resolve(id).whenComplete(() {
      // Without the braces it would wait for the removed one, which is itself.
      _asking.remove(id);
    });
  }

  /// The client whose address stopped working goes last for a while, and the address is forgotten.
  void refused(Stream s) {
    _ready.remove(s.video.id);
    _refused[s.by] = DateTime.now().add(const Duration(minutes: 15));
  }

  void forget() => _ready.clear();

  bool _bad(Client c) => _refused[c.name]?.isAfter(DateTime.now()) ?? false;

  Future<Stream> _resolve(String id) async {
    final all = tube.clients.players;
    Failure? last;
    for (final c in [...all.where((c) => !_bad(c)), ...all.where(_bad)]) {
      try {
        final j = await tube.player(id, c);
        final status = asMap(j['playabilityStatus']);
        final s = readPlayer(j, c.name, agent: c.agent);
        if (status?['status'] == 'OK' && s != null && s.video.id == id) {
          _ready[id] = s;
          if (_ready.length > 12) _ready.remove(_ready.keys.first);
          return s;
        }
        final f = _why(status);
        if (f.kind == Trouble.breather) tube.forgetVisitor();
        // The most telling reason wins: "private" says more than a client that knows nothing.
        if (last == null || last.kind != Trouble.video) last = f;
      } on Failure catch (e) {
        if (e.kind == Trouble.offline) rethrow;
        last ??= e;
        if (e.kind == Trouble.breather) break;
      }
    }
    if (last?.kind == Trouble.breather) tube.rest();
    throw last ?? const Failure('This video does not want to play.');
  }

  static Failure _why(J? status) {
    final s = '${status?['status']}';
    final reason = textOf(status?['reason']) ?? asStr(asList(status?['messages']).firstOrNull) ?? '';
    final l = reason.toLowerCase();
    if (l.contains('bot') || l.contains('unusual traffic')) {
      return Failure('YouTube wants a short break.', why: reason, kind: Trouble.breather);
    }
    if (l.contains('country') || l.contains('region'))
      return Failure('This video is not shown in your country.', why: reason, kind: Trouble.video);
    if (l.contains('private')) return Failure('This video is private.', why: reason, kind: Trouble.video);
    if (l.contains('member'))
      return Failure('This video is only for members of the channel.', why: reason, kind: Trouble.video);
    if (l.contains('age') || l.contains('inappropriate'))
      return Failure('YouTube only shows this one to people who prove their age.', why: reason, kind: Trouble.video);
    if (l.contains('removed') || l.contains('terminated') || l.contains('unavailable') || l.contains('no longer')) {
      return Failure('This video is not there any more.', why: reason, kind: Trouble.video);
    }
    if (s == 'LIVE_STREAM_OFFLINE')
      return Failure(reason.isEmpty ? 'This has not started yet.' : reason, why: s, kind: Trouble.video);
    if (l.contains('payment') || l.contains('purchase') || l.contains('rent'))
      return Failure('This one has to be bought on YouTube.', why: reason, kind: Trouble.video);
    return Failure('This video does not want to play.', why: '$s $reason');
  }
}

/// The best picture that is not taller than [height], in a kind that [codecs] names, best kind first.
Format? pickPicture(
  List<Format> all,
  int height, {
  List<String> codecs = const ['av01', 'vp9', 'vp09', 'avc1'],
  bool hdr = false,
}) {
  final v = all.where((f) => f.isVideo && f.height > 0 && codecs.any(f.codec.startsWith) && (hdr || !f.hdr)).toList();
  if (v.isEmpty) return null;
  int of(Format f) => rung(f.width, f.height);
  final fits = v.where((f) => of(f) <= height).toList();
  final best = fits.isEmpty ? v.map(of).reduce((a, b) => a < b ? a : b) : fits.map(of).reduce((a, b) => a > b ? a : b);
  final same = v.where((f) => of(f) == best).toList()
    ..sort((a, b) {
      if (a.fps != b.fps) return b.fps - a.fps;
      if (a.hdr != b.hdr) return a.hdr ? -1 : 1;
      return codecs.indexWhere(a.codec.startsWith) - codecs.indexWhere(b.codec.startsWith);
    });
  return same.first;
}

Format? pickSound(List<Format> all, {List<String> codecs = const ['opus', 'mp4a'], String? lang, bool small = false}) {
  final kind = all.where((f) => !f.isVideo && !f.drc && codecs.any(f.codec.startsWith)).toList();
  var a = lang == null ? kind.where((f) => f.original).toList() : kind.where((f) => f.lang == lang).toList();
  if (a.isEmpty) a = kind.where((f) => f.original).toList();
  if (a.isEmpty) return null;
  a.sort((x, y) => small ? x.bitrate - y.bitrate : y.bitrate - x.bitrate);
  return a.first;
}
