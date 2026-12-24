import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/failure.dart';
import '../core/web.dart';
import '../youtube/models.dart';
import '../youtube/resolver.dart';
import 'library.dart';

/// Keeps videos on the device, for the plane and the train. Picture and sound stay two files; the player puts them together.
class Saver extends ChangeNotifier {
  Saver(this.web, this.resolver, this.lib, this.dir);
  final Web web;
  final Resolver resolver;
  final Library lib;
  final Directory dir;

  final part = <String, double>{};
  final trouble = <String, Failure>{};
  final _stop = <String>{};
  final _line = <(Video, int)>[];
  bool _busy = false;
  static const _piece = 4 << 20;

  bool busyWith(String id) => part.containsKey(id);
  int get bytes => lib.saved.values.fold(0, (a, s) => a + s.bytes);

  void save(Video v, int height) {
    if (part.containsKey(v.id) || (lib.saved[v.id]?.done ?? false)) return;
    part[v.id] = 0;
    trouble.remove(v.id);
    _line.add((v, height));
    notifyListeners();
    unawaited(_work());
  }

  Future<void> remove(String id) async {
    _stop.add(id);
    part.remove(id);
    trouble.remove(id);
    _line.removeWhere((x) => x.$1.id == id);
    lib.saved.remove(id);
    lib.save(files: true);
    for (final n in ['v', 'a']) {
      final f = File(p.join(dir.path, '$id.$n.mp4'));
      if (f.existsSync()) await f.delete();
    }
    notifyListeners();
  }

  Future<void> _work() async {
    if (_busy) return;
    _busy = true;
    while (_line.isNotEmpty) {
      final (v, h) = _line.removeAt(0);
      _stop.remove(v.id);
      try {
        await _one(v, h);
      } on Failure catch (e) {
        trouble[v.id] = e;
      } on FileSystemException catch (e) {
        trouble[v.id] = Failure('There is no room left on this device.', why: '$e');
      } on Object catch (e) {
        trouble[v.id] = Failure('Saving did not work.', why: '$e');
      }
      part.remove(v.id);
      notifyListeners();
    }
    _busy = false;
  }

  Future<void> _one(Video v, int h) async {
    final s = await resolver.resolve(v.id);
    if (s.live) throw const Failure('A live stream can be saved when it is over.');
    // These two kinds play on every device, also after a move to another one.
    final picture = pickPicture(s.formats, h, codecs: const ['avc1', 'av01']),
        sound = pickSound(s.formats, codecs: const ['mp4a']);
    if (picture == null || sound == null) throw const Failure('YouTube does not give this one away.');
    await dir.create(recursive: true);
    final total = (picture.bytes ?? 0) + (sound.bytes ?? 0);
    var done = 0;
    Future<Format> get(Format f, String name) async {
      final file = File(p.join(dir.path, '${v.id}.$name.mp4'));
      final size = f.bytes ?? 0;
      var have = file.existsSync() ? file.lengthSync() : 0;
      if (have > size) {
        await file.delete();
        have = 0;
      }
      done += have;
      final out = await file.open(mode: FileMode.append);
      try {
        while (have < size) {
          if (_stop.contains(v.id)) throw const Failure('Stopped.');
          final end = min(have + _piece, size) - 1;
          final r = await web.send(
            'GET',
            Uri.parse(f.url),
            headers: {'User-Agent': s.agent, 'Range': 'bytes=$have-$end'},
          );
          if (r.statusCode != 206 && r.statusCode != 200) {
            resolver.refused(s);
            throw Failure('YouTube stopped in the middle. Try again, it goes on from there.', why: '${r.statusCode}');
          }
          await out.writeFrom(r.bodyBytes);
          have += r.bodyBytes.length;
          done += r.bodyBytes.length;
          part[v.id] = total == 0 ? 0 : (done / total).clamp(0, 1).toDouble();
          notifyListeners();
        }
      } finally {
        await out.close();
      }
      return Format(
        itag: f.itag,
        url: file.uri.toString(),
        mime: f.mime,
        codec: f.codec,
        width: f.width,
        height: f.height,
        fps: f.fps,
        bitrate: f.bitrate,
        bytes: size,
        init: f.init,
        index: f.index,
      );
    }

    final a = await get(sound, 'a'), b = await get(picture, 'v');
    lib.saved[v.id] = SavedVideo(
      video: v.copyWith(seconds: s.video.seconds),
      at: DateTime.now(),
      picture: b,
      sound: a,
      bytes: total,
      done: true,
      text: s.text,
    );
    lib.save(files: true);
  }

  /// An iPhone gives the app a new folder with every update. The files are found again by their names.
  void findAgain() {
    var changed = false;
    for (final s in lib.saved.values) {
      Format? here(Format? f, String n) {
        if (f == null) return null;
        final file = File(p.join(dir.path, '${s.video.id}.$n.mp4'));
        if (f.url == file.uri.toString()) return f;
        changed = true;
        return Format(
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
      }

      s
        ..picture = here(s.picture, 'v')
        ..sound = here(s.sound, 'a');
    }
    if (changed) lib.save(files: true);
  }
}
