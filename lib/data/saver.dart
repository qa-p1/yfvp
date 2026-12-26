import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/failure.dart';
import '../core/json.dart';
import '../core/web.dart';
import '../player/hls.dart';
import '../youtube/captions.dart';
import '../youtube/models.dart';
import '../youtube/resolver.dart';
import 'library.dart';

/// One thing that can be downloaded: a quality, or only the sound (height 0), and about how large it is.
typedef Offer = ({int height, int bytes});

/// Keeps videos on the device, for the plane and the train. Picture and sound stay two files, and the player puts them
/// together. When YouTube breaks that off, the same pieces that also play in the app are taken one by one.
class Saver extends ChangeNotifier {
  Saver(this.web, this.resolver, this.lib, this.dir, {this.codecs = _any, this.say = _quiet, this.wifi = _yes});
  final Web web;
  final Resolver resolver;
  final Library lib;
  final Directory dir;

  /// Kinds of pictures that play on this device.
  final List<String> Function() codecs;
  final void Function(String text, {String? action, void Function()? run}) say;

  /// False on mobile data.
  final Future<bool> Function() wifi;
  static Future<bool> _yes() async => true;
  static List<String> _any() => const ['avc1', 'av01'];
  static void _quiet(String t, {String? action, void Function()? run}) {}

  /// What is on its way, and how far it is.
  final part = <String, double>{};
  final trouble = <String, Failure>{};

  /// Deleted a moment ago, and still there in case it was a mistake.
  Set<String> get leaving => _leaving.keys.toSet();
  final _leaving = <String, Timer>{};
  final _stop = <String>{};
  final _line = <String>[];
  Timer? _retry;
  bool _busy = false;

  bool busyWith(String id) => part.containsKey(id);
  int get bytes => lib.saved.values.where((s) => s.done).fold(0, (a, s) => a + s.bytes);
  Directory folder(String id) => Directory(p.join(dir.path, id));
  File _file(String id, String end) => File(p.join(dir.path, '$id.$end'));

  /// What there is to choose from, best first, the sound alone at the end.
  Future<List<Offer>> offers(Video v) async {
    final s = await resolver.resolve(v.id);
    if (s.live) throw const Failure('A live stream can be downloaded when it is over.');
    final sound = pickSound(s.formats, codecs: const ['mp4a'])?.bytes ?? 0;
    final secs = s.video.seconds ?? 0;
    return [
      for (final h in s.heights)
        if (_picture(s, h, exact: true) case final f?)
          (height: h, bytes: (f.bytes ?? f.bitrate * secs ~/ 8) + sound)
        else if (s.hls != null)
          // Only in the list of pieces, which every iPhone reads.
          if (s.formats.where((f) => rung(f.width, f.height) == h && f.codec.startsWith('vp')).firstOrNull
              case final f?)
            (height: h, bytes: (f.bytes ?? f.bitrate * secs ~/ 8) + sound),
      if (sound > 0 || s.hls != null) (height: 0, bytes: sound > 0 ? sound : secs * 16250),
    ];
  }

  Format? _picture(Stream s, int h, {bool exact = false}) {
    final mp4 = s.formats.where((f) => !f.isVideo || f.mime.contains('mp4')).toList();
    final f = pickPicture(mp4, h, codecs: codecs().where((c) => !c.startsWith('vp')).toList());
    return f == null || exact && rung(f.width, f.height) != h ? null : f;
  }

  void save(Video v, int height) {
    final old = lib.saved[v.id];
    if (part.containsKey(v.id) || (old?.done ?? false)) return;
    if (old != null && old.height != height) _throwAway(v.id);
    lib.saved[v.id] = SavedVideo(video: v, at: DateTime.now(), height: height);
    lib.save(files: true);
    _add(v.id);
  }

  void again(String id) => _add(id);

  /// Everything that was not finished when the app was closed, or when the internet went away.
  void goOn() {
    for (final s in lib.saved.values.toList()) {
      final t = trouble[s.video.id];
      if (!s.done && (t == null || t.kind == Trouble.offline)) _add(s.video.id);
    }
  }

  void _add(String id) {
    if (part.containsKey(id)) return;
    part[id] = 0;
    trouble.remove(id);
    _stop.remove(id);
    _line.add(id);
    notifyListeners();
    unawaited(_work());
  }

  /// Deletes it after a moment. Until then [stay] brings it back.
  void leave(String id) {
    _leaving[id]?.cancel();
    _leaving[id] = Timer(const Duration(seconds: 6), () {
      _leaving.remove(id);
      unawaited(remove(id));
    });
    notifyListeners();
  }

  void stay(String id) {
    _leaving.remove(id)?.cancel();
    notifyListeners();
  }

  /// With the choice for it, mobile data is left alone.
  Future<void> _mayGo() async {
    if (lib.settings.downloadWifi && !await wifi()) throw const Failure('It waits for Wi-Fi.', kind: Trouble.offline);
  }

  void _throwAway(String id) {
    for (final n in ['v.mp4', 'a.mp4', 'words.json']) {
      final f = _file(id, n);
      if (f.existsSync()) f.deleteSync();
    }
    if (folder(id).existsSync()) folder(id).deleteSync(recursive: true);
  }

  Future<void> remove(String id) async {
    _stop.add(id);
    part.remove(id);
    trouble.remove(id);
    _line.remove(id);
    lib.saved.remove(id);
    lib.save(files: true);
    try {
      _throwAway(id);
    } on FileSystemException {
      // A piece is still being written. It goes when the work sees that it was stopped.
    }
    notifyListeners();
  }

  Future<void> _work() async {
    if (_busy) return;
    _busy = true;
    while (_line.isNotEmpty) {
      final id = _line.removeAt(0), s = lib.saved[id];
      if (s == null) continue;
      Failure? broken;
      try {
        await _one(s);
      } on Failure catch (e) {
        broken = e;
      } on FileSystemException catch (e) {
        broken = Failure('There is no room left on this device.', why: '$e');
      } on Object catch (e) {
        broken = Failure('The download did not work.', why: '$e');
      }
      part.remove(id);
      if (_stop.remove(id)) {
        try {
          if (lib.saved[id] == null) _throwAway(id);
        } on FileSystemException {
          // Nothing of it is left then.
        }
      } else if (broken == null) {
        say('Downloaded: ${s.video.title}');
      } else {
        trouble[id] = broken;
        if (broken.kind == Trouble.offline) {
          // It goes on by itself, also when the app comes back from the background.
          _retry?.cancel();
          _retry = Timer(const Duration(seconds: 20), goOn);
        } else {
          say('The download stopped. ${broken.say}', action: 'Again', run: () => again(id));
        }
      }
      notifyListeners();
    }
    _busy = false;
  }

  bool _gone(String id) => _stop.contains(id) || lib.saved[id] == null;

  void _step(String id, double to) {
    if (!part.containsKey(id)) return;
    part[id] = to.clamp(0, 1).toDouble();
    notifyListeners();
  }

  Future<void> _one(SavedVideo s) async {
    final id = s.video.id;
    await _mayGo();
    await dir.create(recursive: true);
    // From each client first the whole files, then the many pieces the player would also take.
    Failure? last;
    for (var n = 0; n < 4; n++) {
      if (_gone(id)) return;
      final st = await resolver.resolve(id);
      if (st.live) throw const Failure('A live stream can be downloaded when it is over.');
      final sound = pickSound(st.formats, codecs: const ['mp4a']);
      final exact = s.onlySound ? null : _picture(st, s.height, exact: true);
      final picture = s.onlySound ? null : exact ?? (st.hls == null ? _picture(st, s.height) : null);
      final whole = sound?.bytes != null && (s.onlySound || picture?.bytes != null);
      try {
        if (n.isEven && whole) {
          await _files(s, st, picture, sound!);
        } else if (st.hls != null) {
          await _pieces(s, st);
        } else {
          throw const Failure('YouTube does not give this one away.');
        }
        if (_gone(id)) return;
        await _words(id, st);
        s
          ..text = st.text
          ..loudness = st.loudness
          ..done = true;
        // The list only knew the title. The player also knows how long it is.
        lib.saved[id] = SavedVideo(
          video: s.video.copyWith(seconds: st.video.seconds),
          at: DateTime.now(),
          height: s.height,
          folder: s.folder,
          picture: s.picture,
          sound: s.sound,
          bytes: s.bytes,
          done: true,
          text: s.text,
          loudness: s.loudness,
        );
        lib.save(files: true);
        return;
      } on Failure catch (e) {
        if (e.kind == Trouble.offline) rethrow;
        last = e;
        // The pieces come from the same answer. Only when they fail too, another client is asked.
        if (n.isOdd || st.hls == null) resolver.refused(st);
      } on FormatException catch (e) {
        last = Failure('YouTube does not give this one away.', why: '$e');
      }
    }
    throw last ?? const Failure('The download did not work.');
  }

  Future<void> _files(SavedVideo s, Stream st, Format? picture, Format sound) async {
    final id = s.video.id, total = (picture?.bytes ?? 0) + sound.bytes!;
    var done = 0;
    Future<Format> get(Format f, String name) async {
      final file = _file(id, '$name.mp4'), size = f.bytes!;
      var have = file.existsSync() ? file.lengthSync() : 0;
      // The rest of another quality would make a broken file out of both.
      final mark = _file(id, '$name.from'), kind = '${f.itag} $size';
      if (have > size || have > 0 && (!mark.existsSync() || mark.readAsStringSync() != kind)) {
        await file.delete();
        have = 0;
      }
      await mark.writeAsString(kind);
      done += have;
      var piece = 1 << 20;
      final out = await file.open(mode: FileMode.append);
      try {
        while (have < size) {
          if (_gone(id)) throw const Failure('Stopped.');
          await _mayGo();
          final from = DateTime.now(), end = min(have + piece, size) - 1;
          final r = await web.send(
            'GET',
            Uri.parse(f.url),
            headers: {'User-Agent': st.agent, 'Range': 'bytes=$have-$end'},
          );
          if (r.statusCode != 206 || r.bodyBytes.isEmpty)
            throw Failure('YouTube broke it off.', why: '${r.statusCode} at $have of $size');
          await out.writeFrom(r.bodyBytes);
          have += r.bodyBytes.length;
          done += r.bodyBytes.length;
          // As large as this internet carries in about two seconds.
          final ms = DateTime.now().difference(from).inMilliseconds;
          piece = ms < 1200 ? min(piece * 2, 8 << 20) : (ms > 4000 ? max(piece ~/ 2, 256 << 10) : piece);
          _step(id, done / total);
        }
      } finally {
        await out.close();
      }
      await mark.delete();
      return _at(f, file);
    }

    final a = await get(sound, 'a');
    s
      ..sound = a
      ..picture = picture == null ? null : await get(picture, 'v')
      ..folder = false
      ..bytes = total;
  }

  Future<void> _pieces(SavedVideo s, Stream st) async {
    final id = s.video.id, d = folder(id);
    final agent = {'User-Agent': st.agent};
    Future<String> list(String u) async {
      final r = await web.send('GET', Uri.parse(u), headers: agent);
      if (r.statusCode != 200) throw Failure('YouTube broke it off.', why: 'list ${r.statusCode}');
      return utf8.decode(r.bodyBytes);
    }

    final pick = pickHls(await list(st.hls!), s.height);
    if (pick == null) throw const Failure('YouTube does not give this one away.');
    final tracks = {
      if (pick.picture != null) 'v': atHome(await list(pick.picture!), 'v'),
      if (pick.sound != null) 'a': atHome(await list(pick.sound!), 'a'),
    };
    // Pieces of another quality have the same names.
    final mark = File(p.join(d.path, 'from')), kind = '${pick.height} ${pick.facts['CODECS']}';
    if (d.existsSync() && (!mark.existsSync() || mark.readAsStringSync() != kind)) await d.delete(recursive: true);
    await d.create(recursive: true);
    await mark.writeAsString(kind);
    final all = [for (final t in tracks.values) ...t.pieces];
    var i = 0, ready = 0, bytes = 0;
    Failure? broken;
    Future<void> hand() async {
      while (i < all.length && broken == null) {
        final x = all[i++], f = File(p.join(d.path, x.name));
        if (_gone(id)) return;
        try {
          if (!f.existsSync()) {
            await _mayGo();
            final r = await web.send('GET', Uri.parse(x.url), headers: agent);
            if (r.statusCode != 200 || r.bodyBytes.isEmpty)
              throw Failure('YouTube broke it off.', why: '${x.name}: ${r.statusCode}');
            // Whole or not at all, so that what is there can be trusted the next time.
            final half = File('${f.path}.half');
            await half.writeAsBytes(r.bodyBytes);
            await half.rename(f.path);
          }
          bytes += f.lengthSync();
          _step(id, ++ready / all.length);
        } on Failure catch (e) {
          broken ??= e;
        }
      }
    }

    await Future.wait([for (var n = 0; n < 4; n++) hand()]);
    if (broken != null) throw broken!;
    if (_gone(id)) return;
    for (final t in tracks.entries) {
      await File(p.join(d.path, '${t.key}.m3u8')).writeAsString(t.value.text);
    }
    await File(p.join(d.path, 'all.m3u8')).writeAsString(pick.text);
    s
      ..folder = true
      ..picture = null
      ..sound = null
      ..bytes = bytes;
  }

  /// What is said in it, so that captions and the search in the words work without internet too.
  Future<void> _words(String id, Stream st) async {
    if (st.captions.isEmpty) return;
    final want = lib.settings.captionLang;
    int worth(Caption c) => (c.lang.split('-').first == want ? 2 : 0) + (c.auto ? 0 : 1);
    final best = ([...st.captions]..sort((a, b) => worth(b) - worth(a))).first;
    try {
      final l = await loadCaption(web, best, agent: st.agent);
      if (l.isEmpty) return;
      await _file(id, 'words.json').writeAsString(
        jsonEncode([
          for (final x in l) [x.start, x.end, x.text],
        ]),
      );
    } on Object {
      // It plays without.
    }
  }

  Future<List<Line>> words(String id) async {
    final f = _file(id, 'words.json');
    try {
      if (!f.existsSync()) return const [];
      return [
        for (final x in asList(jsonDecode(await f.readAsString())))
          if (x case [final num a, final num b, final String t]) Line(a.toDouble(), b.toDouble(), t),
      ];
    } on Object {
      return const [];
    }
  }

  static Format _at(Format f, File file) => Format(
    itag: f.itag,
    url: file.uri.toString(),
    mime: f.mime,
    codec: f.codec,
    width: f.width,
    height: f.height,
    fps: f.fps,
    bitrate: f.bitrate,
    bytes: f.bytes,
    init: f.init,
    index: f.index,
  );

  /// An iPhone gives the app a new folder with every update. The files are found again by their names.
  void findAgain() {
    var changed = false;
    for (final s in lib.saved.values) {
      Format? here(Format? f, String n) {
        if (f == null) return null;
        final file = _file(s.video.id, '$n.mp4');
        if (f.url == file.uri.toString()) return f;
        changed = true;
        return _at(f, file);
      }

      s
        ..picture = here(s.picture, 'v')
        ..sound = here(s.sound, 'a');
    }
    if (changed) lib.save(files: true);
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }
}
