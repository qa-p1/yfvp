import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/failure.dart';
import '../core/json.dart';
import '../core/store.dart';
import '../youtube/youtube.dart';
import 'library.dart';

/// The pictures of channels. The signed-in feed comes without them, so they are asked for once, with the smallest question
/// there is, and kept.
class Faces extends ChangeNotifier {
  Faces(this.yt, this.lib, this.store) {
    for (final e in (asMap(store.read('faces')) ?? const {}).entries) {
      if (e.value case final String u) _known[e.key] = u;
    }
  }
  final YouTube yt;
  final Library lib;
  final Store store;
  final _known = <String, String>{};
  final _asked = <String>{};
  final _line = <String>[];
  int _hands = 0;

  /// What is known of it now. When nothing is, it is looked for, and listeners hear of it.
  String? of(String id) {
    final u = _known[id] ?? lib.follows.where((c) => c.id == id).firstOrNull?.avatar;
    if (u != null || !_asked.add(id)) return u;
    _line.add(id);
    if (_hands < 2) unawaited(_work());
    return null;
  }

  void learn(String? id, String? url) {
    if (id == null || url == null || _known[id] == url) return;
    _known.remove(id);
    _known[id] = url;
    if (_known.length > 1500) _known.remove(_known.keys.first);
    store.write('faces', () => _known);
  }

  Future<void> _work() async {
    _hands++;
    while (_line.isNotEmpty) {
      // The newest wish first: those were asked for by what is on the screen now.
      final id = _line.removeLast();
      try {
        learn(id, await yt.face(id));
        notifyListeners();
      } on Failure {
        // A letter stands there until the next start.
        _line.clear();
      }
    }
    _hands--;
  }
}
