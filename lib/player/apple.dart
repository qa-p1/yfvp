import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'engine.dart';

/// Talks to ios/Runner/Player.swift.
class AppleEngine extends Engine {
  AppleEngine() {
    _sub = const EventChannel('yfvp/player/events').receiveBroadcastStream().listen(_hear, onError: (_) {});
    unawaited(_codecs());
  }

  static const _do = MethodChannel('yfvp/player');
  late final StreamSubscription<Object?> _sub;
  double _w = 0, _h = 0;

  Source? _source;
  double _rate = 1;

  /// True once the video comes out of plain files. Only those go faster than [_list].
  bool _files = false;
  Future<void>? _changing;
  static const double _list = 2;

  Future<void> _codecs() async {
    if (await _do.invokeMethod<bool>('hevc', {'codec': 'av01.0.08M.08'}) ?? false) codecs = const ['av01', 'avc1'];
  }

  @override
  List<String> codecs = const ['avc1'];
  @override
  bool get wantsOne => true;

  void _hear(Object? e) {
    if (e is! Map) return;
    double? n(String k) => (e[k] as num?)?.toDouble();
    if (n('length') case final v? when v > 0) length.value = v;
    if (n('at') case final v?) at.value = v;
    if (n('loaded') case final v?) loaded.value = v;
    if (n('width') case final v?) {
      _w = v;
      _h = n('height') ?? _h;
      if (_w > 0 && _h > 0) size.value = Size(_w, _h);
    }
    if (e['playing'] case final bool b) playing.value = b;
    if (e['waiting'] case final bool b) waiting.value = b;
    if (e['pip'] case final bool b) small.value = b;
    if (e['tv'] case final bool b) onTv.value = b;
    if (e['sideways'] case final bool b) sideways.value = b;
    if (e['ended'] == true) onEnd?.call();
    if (e['error'] case final String s) onError?.call(s);
    if (e['do'] case final String s) onAsk?.call(Ask.values.byName(s), n('to') ?? 0);
  }

  /// Something is being downloaded. It gets a little time when the app is left.
  static Future<void> busy(bool on) => _do.invokeMethod<void>('busy', {'on': on});

  /// False on mobile data. Also before anything was played.
  static Future<bool> wifi() async => await _do.invokeMethod<bool>('wifi') ?? true;

  Future<T?> _tell<T>(String what, [Map<String, Object?>? a]) => _do.invokeMethod<T>(what, a);

  @override
  Future<void> open(Source s) {
    size.value = Size.zero;
    length.value = 0;
    loaded.value = 0;
    at.value = s.start;
    waiting.value = true;
    _source = s;
    // A file on the phone itself is one already.
    _files = !s.live && !s.url.contains('.m3u8');
    _changing = null;
    _rate = s.rate;
    fastest.value = 4;
    if (s.rate > _list && !_files) unawaited(_changing = _toFiles(s).whenComplete(() => _changing = null));
    return _tell('open', {
      'url': s.url,
      'headers': s.headers,
      'start': s.start,
      'rate': _files ? s.rate : min(s.rate, _list),
      'play': s.play,
      'language': s.language,
      'width': s.width.toDouble(),
      'height': s.height.toDouble(),
    });
  }

  @override
  Future<void> play() => _tell('play');
  @override
  Future<void> pause() => _tell('pause');
  @override
  Future<void> seek(double to, {bool exact = true}) {
    at.value = to;
    return _tell('seek', {'to': to, 'exact': exact});
  }

  @override
  Future<void> rate(double r) async {
    _rate = r;
    await _tell<void>('rate', {'to': _files ? r : min(r, _list)});
    final s = _source;
    if (r > _list && !_files && s != null) unawaited(_changing ??= _toFiles(s).whenComplete(() => _changing = null));
  }

  /// Player.swift says why. The video goes on meanwhile, twice as fast.
  Future<void> _toFiles(Source s) async {
    var done = false;
    try {
      final f = await s.files?.call();
      if (f != null && identical(s, _source))
        done = await _tell<bool>('files', {'picture': f.picture, 'sound': f.sound}) ?? false;
    } on Object catch (e) {
      debugPrint('player: no files: $e');
    }
    if (!identical(s, _source)) return;
    _files = done;
    if (done) {
      await _tell<void>('rate', {'to': _rate});
    } else if (_rate > _list) {
      fastest.value = _list;
    }
  }

  @override
  Future<void> volume(double v) => _tell('volume', {'to': v.clamp(0.0, 1.0)});
  @override
  Future<void> limit(int width, int height) => _tell('limit', {'width': width.toDouble(), 'height': height.toDouble()});
  @override
  Future<void> fill(bool on) => _tell('fill', {'on': on});
  @override
  Future<void> listen(bool on) => _tell('listen', {'on': on});
  @override
  Future<void> close() {
    _source = null;
    playing.value = waiting.value = false;
    at.value = length.value = loaded.value = 0;
    return _tell('close');
  }

  @override
  Future<void> describe({
    required String title,
    required String channel,
    required String picture,
    Uint8List? bytes,
    bool live = false,
  }) => _tell('info', {'title': title, 'channel': channel, 'picture': picture, 'pictureBytes': ?bytes, 'live': live});
  @override
  Future<void> around({required bool next, required bool previous}) =>
      _tell('around', {'next': next, 'previous': previous});
  @override
  Future<void> choices({required bool background, required bool pip, required int jump}) =>
      _tell('choices', {'background': background, 'pip': pip, 'jump': jump.toDouble()});
  @override
  Future<bool> onWifi() => wifi();
  @override
  Future<bool> canSmall() async => await _tell<bool>('canPip') ?? false;
  @override
  Future<void> setSmall(bool on) => _tell('pip', {'on': on});
  @override
  Future<bool> tv() async => await _tell<bool>('tv') ?? false;
  @override
  Future<double?> brightness([double? to]) => _tell<double>('brightness', {'to': ?to});
  @override
  Future<double?> loudness([double? to]) => _tell<double>('loudness', {'to': ?to});

  @override
  bool get canTurn => !small.value && !onTv.value;
  @override
  Future<void> turnRest(Rect? rest) => _tell(
    'turnRest',
    rest == null ? null : {'x': rest.left, 'y': rest.top, 'width': rest.width, 'height': rest.height},
  );
  @override
  Future<String?> turnBegin({required bool full}) => _tell<String>('turnBegin', {'full': full});
  @override
  Future<void> turnEnd() => _tell('turnEnd');

  @override
  Widget view() => const UiKitView(viewType: 'yfvp/video', hitTestBehavior: PlatformViewHitTestBehavior.transparent);

  @override
  void dispose() => _sub.cancel();
}
