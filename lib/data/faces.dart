import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/failure.dart';
import '../core/json.dart';
import '../core/store.dart';
import '../youtube/models.dart';
import '../youtube/youtube.dart';
import 'library.dart';

/// The pictures of channels, and who made a video. The signed-in feed often comes without them, so they are asked for once,
/// with the smallest question there is, and kept.
class Faces extends ChangeNotifier {
  Faces(this.yt, this.lib, this.store) {
    for (final (name, to) in [('faces', _known), ('owners', _owner), ('names', _named)]) {
      for (final e in (asMap(store.read(name)) ?? const {}).entries) {
        if (e.value case final String s) to[e.key] = s;
      }
    }
  }
  final YouTube yt;
  final Library lib;
  final Store store;

  /// The picture of a channel, and the channel of a video.
  final _known = <String, String>{}, _owner = <String, String>{};

  /// The channel that was found for a name. Good enough for a picture, but not for opening it: names are not unique.
  final _named = <String, String>{};

  /// What is still to be asked, the newest wish last. The key is the id or the name of a channel.
  final _line = <String, Future<void> Function()>{};
  final _doing = <String>{}, _done = <String>{};

  /// Addresses with nothing behind them any more, and whose picture was looked for a second time because of that.
  final _dead = <String>{}, _twice = <String>{};
  static const _most = 6, _longest = 80;
  int _hands = 0, _breaks = 0;
  bool _called = false, _ended = false;
  Timer? _pause;

  /// All lists bring the same picture in other sizes. One size is loaded once.
  static String sized(String url) => url.replaceFirst(RegExp(r'=s\d+'), '=s176');

  /// What is known of it now. When nothing is, it is looked for, and listeners hear of it.
  String? of(String id) {
    final u = _known[id] ?? lib.follows.where((c) => c.id == id).firstOrNull?.avatar;
    if (u != null && !isGone(u)) return sized(u);
    _want(id, () async {
      learn(id, await yt.face(id), sure: true);
    });
    return null;
  }

  /// The channel of a video, as far as it is known.
  String? owner(Video v) => v.channelId ?? _owner[v.id];

  /// The picture of the one who made a video, even when the list did not say who that is.
  String? face(Video v) {
    if (v.avatar case final a? when !isGone(a)) return sized(a);
    if (owner(v) case final id?) return of(id);
    if (v.mine || v.channel.isEmpty) return null;
    // Ten videos of one channel are one question.
    final same = _named[v.channel] ?? lib.follows.where((c) => c.name == v.channel).firstOrNull?.id;
    if (same != null) return of(same);
    _want('by ${v.channel}', () => _ask(v));
    return null;
  }

  /// Who made it. Asks when the list did not say.
  Future<Channel> find(Video v) async {
    final id = owner(v);
    if (id != null) return Channel(id: id, name: v.channel, avatar: v.avatar ?? _known[id]);
    final c = await _ask(v);
    if (c == null) throw const Failure('YouTube does not say who made this.', kind: Trouble.video);
    return c;
  }

  Future<Channel?> _ask(Video v) async {
    final c = await yt.owner(v.id);
    if (c == null) return null;
    for (final (name, to, key) in [('owners', _owner, v.id), ('names', _named, v.channel)]) {
      to.remove(key);
      to[key] = c.id;
      if (to.length > 600) to.remove(to.keys.first);
      store.write(name, () => to);
    }
    learn(c.id, c.avatar, sure: true);
    if (!_ended) notifyListeners();
    return c;
  }

  /// Remembers a picture that some list brought. Only when it is [sure] does it take the place of another one.
  void learn(String? id, String? url, {bool sure = false}) {
    if (id == null || id.isEmpty || url == null || isGone(url)) return;
    final old = _known[id], now = sized(url);
    if (old != null && (!sure || Uri.parse(old).path == Uri.parse(now).path)) return;
    _known.remove(id);
    _known[id] = now;
    if (_known.length > 1500) _known.remove(_known.keys.first);
    store.write('faces', () => _known);
    if (sure && !_ended) notifyListeners();
  }

  bool isGone(String url) => _dead.contains(sized(url));

  /// There is nothing at this address any more, because the channel has a new picture. It is looked for once.
  void gone(String id, String url) {
    if (!_dead.add(sized(url))) return;
    _known.remove(id);
    if (_twice.add(id)) _done.remove(id);
    if (!_ended) notifyListeners();
  }

  void forget() {
    for (final x in [_known, _owner, _named, _line]) {
      x.clear();
    }
    _done.clear();
  }

  void _want(String key, Future<void> Function() job) {
    if (_done.contains(key) || _doing.contains(key)) return;
    // The newest wish last, and taken first: those are on the screen now. What was scrolled past long ago is let go.
    _line.remove(key);
    _line[key] = job;
    if (_line.length > _longest) _line.remove(_line.keys.first);
    _call();
  }

  void _call() {
    if (_called || _ended || _pause != null) return;
    _called = true;
    scheduleMicrotask(() {
      _called = false;
      for (var n = min(_most - _hands, _line.length); n > 0; n--) {
        unawaited(_work());
      }
    });
  }

  Future<void> _work() async {
    _hands++;
    while (_line.isNotEmpty && _pause == null && !_ended) {
      final key = _line.keys.last, job = _line.remove(key)!;
      _doing.add(key);
      try {
        await job();
        _done.add(key);
        _breaks = 0;
      } on Failure catch (e) {
        if (e.kind == Trouble.offline || e.kind == Trouble.breather) {
          _line.putIfAbsent(key, () => job);
          _wait();
        } else {
          _done.add(key);
        }
      } on Object {
        // An answer nobody expected. The letter stays.
        _done.add(key);
      }
      _doing.remove(key);
    }
    _hands--;
  }

  /// No internet, or YouTube wants a break. The wishes stay, and are asked for later.
  void _wait() {
    if (_pause != null || _ended) return;
    final rest = yt.tube.restUntil?.difference(DateTime.now()).inSeconds ?? 0;
    _pause = Timer(Duration(seconds: max(rest + 1, 15 << min(_breaks++, 5))), again);
  }

  /// Goes on with what could not be asked before.
  void again() {
    _pause?.cancel();
    _pause = null;
    _call();
  }

  @override
  void dispose() {
    _ended = true;
    _pause?.cancel();
    super.dispose();
  }
}
