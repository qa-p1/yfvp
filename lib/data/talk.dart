import 'package:flutter/foundation.dart';

import '../core/failure.dart';
import '../youtube/models.dart';
import '../youtube/youtube.dart';
import 'library.dart';
import 'rules.dart';

/// The answers to one comment.
class Replies {
  final list = <Comment>[];
  String? next;
  bool open = false, busy = false;
  Failure? failure;
}

/// The comments of one video. They stay when somebody looks at something else, so nothing is asked twice.
class Talk extends ChangeNotifier {
  Talk(this.yt, this.lib);
  final YouTube yt;
  final Library lib;

  final all = <Comment>[];
  final replies = <String, Replies>{};
  bool busy = false, started = false, byNew = false;
  Failure? failure;

  /// Left out, because they sell something.
  int hidden = 0;
  String? _next, _newest, _top;
  int _turn = 0;

  bool get more => _next != null;
  bool get canSort => _newest != null;

  void begin(String token) {
    if (started) return;
    started = true;
    _top = token;
    _ask(token, fresh: true);
  }

  /// The next ones, or the same ones again when they did not come.
  Future<void> go() => _ask(_next ?? (byNew ? _newest! : _top!), fresh: _next == null);

  Future<void> sort({required bool newest}) async {
    if (byNew == newest || _newest == null) return;
    byNew = newest;
    await _ask(newest ? _newest! : _top!, fresh: true);
  }

  Future<void> _ask(String token, {bool fresh = false}) async {
    // Another order is another question. What the first one still brings is not wanted any more.
    if (busy && !fresh) return;
    final turn = fresh ? ++_turn : _turn;
    busy = true;
    failure = null;
    if (fresh) {
      all.clear();
      hidden = 0;
      _next = null;
    }
    notifyListeners();
    try {
      final p = await yt.comments(token);
      if (turn != _turn) return;
      final have = {for (final c in all) c.id};
      for (final c in p.comments) {
        if (lib.settings.noSpam && Rules.spam(c)) {
          hidden++;
        } else if (have.add(c.id)) {
          all.add(c);
        }
      }
      _next = p.next;
      _newest ??= p.newestToken;
    } on Failure catch (e) {
      if (turn == _turn) failure = e;
    } on Object catch (e) {
      if (turn == _turn) failure = Failure('The comments do not want to load.', why: '$e');
    }
    if (turn != _turn) return;
    busy = false;
    notifyListeners();
  }

  /// Opens the answers to a comment, or puts them away. They are asked for once.
  void answers(Comment c) {
    final r = replies[c.id] ??= Replies();
    r.open = !r.open;
    notifyListeners();
    if (r.open && r.list.isEmpty) moreAnswers(c);
  }

  Future<void> moreAnswers(Comment c) async {
    final r = replies[c.id]!, t = r.list.isEmpty ? c.repliesToken : r.next;
    if (r.busy || t == null) return;
    r
      ..busy = true
      ..failure = null;
    notifyListeners();
    try {
      final p = await yt.comments(t);
      final have = {for (final x in r.list) x.id};
      r
        ..list.addAll(p.comments.where((x) => have.add(x.id)))
        ..next = p.comments.isEmpty ? null : p.next;
    } on Failure catch (e) {
      r.failure = e;
    } on Object catch (e) {
      r.failure = Failure('The replies do not want to load.', why: '$e');
    }
    r.busy = false;
    notifyListeners();
  }
}

/// The comments of the last few videos.
class Talks {
  Talks(this.yt, this.lib);
  final YouTube yt;
  final Library lib;
  final _all = <String, Talk>{};

  Talk of(String id) {
    final t = _all.remove(id) ?? Talk(yt, lib);
    _all[id] = t;
    if (_all.length > 4) _all.remove(_all.keys.first);
    return t;
  }

  void forget() => _all.clear();
}
