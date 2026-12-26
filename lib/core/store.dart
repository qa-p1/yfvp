import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Small files of JSON in the app's own folder. A file is written beside the old one and then takes its place, so a phone
/// that dies in the middle never leaves half a file.
class Store {
  Store(this.dir);
  final Directory dir;
  final _waiting = <String, Object? Function()>{};
  Timer? _timer;
  Future<void> _last = Future.value();

  File _file(String name) => File(p.join(dir.path, '$name.json'));

  Object? read(String name) {
    final f = _file(name);
    try {
      return f.existsSync() ? jsonDecode(f.readAsStringSync()) : null;
    } on FormatException {
      // Kept aside instead of being written over.
      f.renameSync('${f.path}.broken');
      return null;
    } on FileSystemException {
      return null;
    }
  }

  /// [make] is called when it is time to write, so ten changes in a row are one write.
  void write(String name, Object? Function() make) {
    _waiting[name] = make;
    _timer ??= Timer(const Duration(milliseconds: 600), flush);
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final now = Map.of(_waiting);
    _waiting.clear();
    return _last = _last.then((_) async {
      for (final e in now.entries) {
        final f = _file(e.key), t = File('${f.path}.new');
        try {
          await dir.create(recursive: true);
          await t.writeAsString(jsonEncode(e.value()), flush: true);
          await t.rename(f.path);
        } on FileSystemException catch (x) {
          // No room, perhaps. The old file is still whole, the other files are not held up by it, and it is tried again soon.
          debugPrint('store: $x');
          _waiting.putIfAbsent(e.key, () => e.value);
          _timer ??= Timer(const Duration(seconds: 20), flush);
        }
      }
    });
  }

  Future<void> erase() async {
    _timer?.cancel();
    _timer = null;
    _waiting.clear();
    await _last;
    if (!dir.existsSync()) return;
    for (final f in dir.listSync().whereType<File>()) {
      if (f.path.endsWith('.json') || f.path.endsWith('.broken') || f.path.endsWith('.new')) await f.delete();
    }
  }
}
