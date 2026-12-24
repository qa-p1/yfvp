import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'engine.dart';

/// mpv, for Android and computers, and for the files that Apple's player doesn't know.
class MpvEngine extends Engine {
  MpvEngine() {
    final s = _p.stream;
    _subs = [
      s.position.listen((d) => at.value = d.inMilliseconds / 1000),
      s.duration.listen((d) => length.value = d.inMilliseconds / 1000),
      s.buffer.listen((d) => loaded.value = d.inMilliseconds / 1000),
      s.playing.listen((b) => playing.value = b),
      s.buffering.listen((b) => waiting.value = b),
      s.width.listen((_) => _size()),
      s.height.listen((_) => _size()),
      s.completed.listen((b) {
        if (b && _opened) onEnd?.call();
      }),
      s.error.listen((e) {
        // mpv also tells of small things here: a caption it could not read, or a graphics card that does not help, after which it
        // does the work itself.
        if (!e.contains('codec') &&
            RegExp('Failed to open|Failed to recognize|HTTP error|loading failed', caseSensitive: false).hasMatch(e))
          onError?.call(e);
      }),
    ];
  }

  final Player _p = Player(
    configuration: const PlayerConfiguration(title: 'yfvp', bufferSize: 64 * 1024 * 1024),
  );
  late final VideoController _c = VideoController(_p);
  late final List<StreamSubscription<Object?>> _subs;
  final _fill = ValueNotifier(false);
  bool _opened = false;

  void _size() {
    final w = _p.state.width, h = _p.state.height;
    if (w != null && h != null && w > 0 && h > 0) size.value = Size(w.toDouble(), h.toDouble());
  }

  Future<void> _set(String k, String v) async {
    if (_p.platform case final NativePlayer n) await n.setProperty(k, v);
  }

  @override
  List<String> get codecs => const ['av01', 'vp9', 'vp09', 'avc1'];
  @override
  bool get wantsOne => false;
  @override
  double get loudest => 2;

  @override
  Future<void> open(Source s) async {
    _opened = false;
    size.value = Size.zero;
    at.value = s.start;
    await _set('volume-max', '200');
    await _set('audio-pitch-correction', 'yes');
    await _set('ytdl', 'no');
    if (Platform.environment['YFVP_AUDIO_OUT'] case final ao?) await _set('ao', ao);
    await _p.open(
      Media(
        s.url,
        httpHeaders: s.headers,
        start: s.start > 0 ? Duration(milliseconds: (s.start * 1000).round()) : null,
      ),
      play: false,
    );
    if (s.sound case final a?) await _p.setAudioTrack(AudioTrack.uri(a));
    await _p.setRate(s.rate);
    if (s.play) await _p.play();
    _opened = true;
  }

  @override
  Future<void> play() => _p.play();
  @override
  Future<void> pause() => _p.pause();
  @override
  Future<void> seek(double to, {bool exact = true}) {
    at.value = to;
    return _p.seek(Duration(milliseconds: (to * 1000).round()));
  }

  @override
  Future<void> rate(double r) => _p.setRate(r);
  @override
  Future<void> volume(double v) => _p.setVolume(v * 100);
  @override
  Future<void> limit(int width, int height) async {}
  @override
  Future<void> fill(bool on) async => _fill.value = on;
  @override
  Future<void> listen(bool on) => _set('vid', on ? 'no' : 'auto');
  @override
  Future<void> close() async {
    _opened = false;
    await _p.stop();
    at.value = length.value = loaded.value = 0;
  }

  @override
  Widget view() => ValueListenableBuilder(
    valueListenable: _fill,
    builder: (_, f, _) => Video(
      controller: _c,
      controls: NoVideoControls,
      fit: f ? BoxFit.cover : BoxFit.contain,
      pauseUponEnteringBackgroundMode: false,
    ),
  );

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _p.dispose();
  }
}
