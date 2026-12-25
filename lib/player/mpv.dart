import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../system/device.dart';
import '../system/session.dart';
import 'engine.dart';

/// mpv, for Android and computers, and for the files that Apple's player doesn't know.
class MpvEngine extends Engine {
  MpvEngine({Device? device, this.session, this.cache}) : device = device ?? Device() {
    final s = _p.stream;
    _subs = [
      s.position.listen((d) => _later == null ? at.value = d.inMilliseconds / 1000 : null),
      s.duration.listen((d) {
        length.value = d.inMilliseconds / 1000;
        final to = _later;
        if (to == null || length.value == 0) return;
        _later = null;
        unawaited(seek(to));
      }),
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
            RegExp('Failed to open|Failed to recognize|HTTP error|loading failed', caseSensitive: false).hasMatch(e) &&
            // The video before this one, which nobody wants any more, breaks off with a word too.
            (!e.contains('http://127.0.0.1') || _urls.any(e.contains)))
          onError?.call(e);
      }),
    ];
    session?.onAsk = (a, to) => onAsk?.call(a, to);
    session?.onQuiet = (q) {
      _quiet = q;
      unawaited(_p.setVolume(_level * _quiet * 100));
    };
    this.device.onClosed = () => onAsk?.call(Ask.pause, 0);
    this.device.small.addListener(_smallChanged);
    this.device.sideways.addListener(_sidewaysChanged);
    for (final l in [playing, waiting, length, size]) {
      l.addListener(_tell);
    }
    playing.addListener(_loud);
    at.addListener(_tellTime);
    if (Platform.isAndroid) _life = AppLifecycleListener(onStateChange: _left);
  }

  final Device device;
  final Session? session;
  final Directory? cache;
  AppLifecycleListener? _life;
  Now _now = const Now();
  bool _background = true, _pip = true, _listening = false, _away = false, _open = false;
  double _speed = 1, _level = 1, _quiet = 1, _lastAt = 0;
  DateTime _lastTold = DateTime(0);

  void _smallChanged() => small.value = device.small.value;
  void _sidewaysChanged() => sideways.value = device.sideways.value;

  void _loud() {
    if (playing.value) unawaited(session?.loud());
  }

  void _tell() {
    device.leaving(small: _open && _pip && playing.value && !_listening, video: size.value);
    if (!_open) return;
    _lastTold = DateTime.now();
    _lastAt = at.value;
    session?.show(
      Now(
        title: _now.title,
        channel: _now.channel,
        picture: _now.picture,
        live: _now.live,
        next: _now.next,
        previous: _now.previous,
        length: length.value,
        at: at.value,
        speed: _speed,
        playing: playing.value,
        waiting: waiting.value && playing.value,
      ),
    );
  }

  /// The system counts on by itself. It has to hear of jumps, and now and then, so that both stay together.
  void _tellTime() {
    if (!_open) return;
    final past = DateTime.now().difference(_lastTold).inMilliseconds / 1000;
    final here = playing.value ? _lastAt + past * _speed : _lastAt;
    // Linux and Windows only show the last number they were given.
    if (past >= (Platform.isLinux || Platform.isWindows ? 1 : 15) || (at.value - here).abs() > 1.5) _tell();
  }

  /// Android: nobody sees yfvp any more, or somebody does again.
  void _left(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && !_away) {
      _away = true;
      if (!_background && playing.value) onAsk?.call(Ask.pause, 0);
      // A picture that nobody sees costs battery and data.
      unawaited(_set('vid', 'no'));
    } else if (s == AppLifecycleState.resumed && _away) {
      _away = false;
      // First the surface, which Android has taken away, and then the picture.
      Timer(const Duration(milliseconds: 250), () => _away || _listening ? null : unawaited(_set('vid', 'auto')));
    }
  }

  final Player _p = Player(
    configuration: const PlayerConfiguration(title: 'yfvp', bufferSize: 64 * 1024 * 1024),
  );
  late final VideoController _c = VideoController(
    _p,
    configuration: VideoControllerConfiguration(
      vo: Platform.environment['YFVP_VIDEO_OUT'],
      enableHardwareAcceleration: _graphics,
    ),
  );
  late final List<StreamSubscription<Object?>> _subs;
  final _fill = ValueNotifier(false);
  bool _opened = false;

  /// Counts what was opened and closed. Whoever comes second doesn't wait for the first, which then has nothing more to say.
  int _turn = 0;
  List<String> _urls = const [];

  /// A jump that has to wait until mpv knows the file. Before that it would forget it.
  double? _later;

  void _size() {
    final w = _p.state.width, h = _p.state.height;
    if (w != null && h != null && w > 0 && h > 0) size.value = Size(w.toDouble(), h.toDouble());
  }

  Future<void> _set(String k, String v) async {
    if (_p.platform case final NativePlayer n) await n.setProperty(k, v);
  }

  @override
  List<String> get codecs => switch (device.codecs) {
    final own? => [
      for (final c in own) ...[c, if (c == 'vp9') 'vp09'],
      // Every device can do this one, if it must.
      if (!own.contains('avc1')) 'avc1',
    ],
    // Every computer shows H.264 without effort. The others only exist, or only pay, above 1080.
    _ => const ['avc1', 'vp9', 'vp09', 'av01'],
  };
  @override
  bool get wantsOne => false;
  @override
  double get loudest => 2;

  @override
  Future<void> open(Source s) async {
    final turn = ++_turn;
    _opened = false;
    _open = true;
    _speed = s.rate;
    _later = null;
    _urls = [s.url, ?s.sound];
    size.value = Size.zero;
    at.value = s.start;
    // A file that is opened before mpv has a surface to draw on can stay without a picture for good.
    await _c.platform.future.timeout(const Duration(seconds: 10));
    await _set('volume-max', '200');
    await _set('audio-pitch-correction', 'yes');
    await _set('ytdl', 'no');
    if (Platform.environment['YFVP_AUDIO_OUT'] case final ao?) await _set('ao', ao);
    if (Platform.environment['YFVP_MPV_LOG'] case final to?) await _set('log-file', to);
    if (turn != _turn) return;
    await _p.open(
      Media(
        s.url,
        httpHeaders: s.headers,
        start: s.start > 0 ? Duration(milliseconds: (s.start * 1000).round()) : null,
      ),
      play: false,
    );
    if (turn != _turn) return;
    if (s.sound case final a?) await _p.setAudioTrack(AudioTrack.uri(a));
    if (turn != _turn) return;
    // The finger may be faster than the video.
    await _p.setRate(_speed);
    if (turn != _turn) return;
    if (s.play) await _p.play();
    if (turn != _turn) return;
    _opened = true;
    if (_away) await _set('vid', 'no');
    _tell();
  }

  @override
  Future<Map<String, String>> facts() async => {
    if (_p.platform case final NativePlayer n)
      for (final k in const [
        'pause',
        'core-idle',
        'idle-active',
        'paused-for-cache',
        'seeking',
        'eof-reached',
        'time-pos',
        'audio-pts',
        'current-ao',
        'vo-configured',
        'demuxer-cache-time',
        'duration',
        'track-list/count',
        'current-tracks/audio/demux-samplerate',
      ])
        k: await n.getProperty(k),
  };

  @override
  Future<void> play() {
    session?.decided();
    return _p.play();
  }

  @override
  Future<void> pause() {
    session?.decided();
    return _p.pause();
  }

  @override
  Future<void> seek(double to, {bool exact = true}) {
    at.value = to;
    if (_p.state.duration == Duration.zero) {
      _later = to;
      return Future.value();
    }
    return _p.seek(Duration(milliseconds: (to * 1000).round()));
  }

  @override
  Future<void> rate(double r) async {
    _speed = r;
    await _p.setRate(r);
    _tell();
  }

  @override
  Future<void> volume(double v) {
    _level = v;
    return _p.setVolume(v * _quiet * 100);
  }

  @override
  Future<void> limit(int width, int height) async {}
  @override
  Future<void> fill(bool on) async => _fill.value = on;
  @override
  Future<void> listen(bool on) async {
    _listening = on;
    _tell();
    await _set('vid', on || _away ? 'no' : 'auto');
  }

  @override
  Future<void> close() async {
    _turn++;
    _later = null;
    _urls = const [];
    _opened = _open = false;
    device.leaving(small: false, video: Size.zero);
    session
      ?..decided()
      ..gone();
    await _p.stop();
    at.value = length.value = loaded.value = 0;
  }

  @override
  Future<void> describe({
    required String title,
    required String channel,
    required String picture,
    Uint8List? bytes,
    bool live = false,
  }) async {
    var u = picture.isEmpty ? null : Uri.tryParse(picture);
    // Windows wants an address, the others are quicker with a file.
    if (bytes != null && cache != null && session != null && !Platform.isWindows)
      u = await Session.keep(cache!, picture.hashCode.toRadixString(16), bytes);
    _now = Now(title: title, channel: channel, picture: u, live: live, next: _now.next, previous: _now.previous);
    _tell();
  }

  @override
  Future<void> around({required bool next, required bool previous}) async {
    _now = Now(
      title: _now.title,
      channel: _now.channel,
      picture: _now.picture,
      live: _now.live,
      next: next,
      previous: previous,
    );
    _tell();
  }

  @override
  Future<void> choices({required bool background, required bool pip, required int jump}) async {
    _background = background;
    _pip = pip;
    _tell();
  }

  @override
  Future<bool> onWifi() => device.onWifi();
  @override
  Future<double?> brightness([double? to]) => device.brightness(to);
  @override
  Future<double?> loudness([double? to]) => device.loudness(to);
  @override
  bool get smallIsAll => true;
  @override
  Future<bool> canSmall() => device.canSmall();
  @override
  Future<void> setSmall(bool on) => device.setSmall(on, size.value);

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
    _life?.dispose();
    device.small.removeListener(_smallChanged);
    device.sideways.removeListener(_sidewaysChanged);
    _p.dispose();
  }
}

/// media_kit ends the whole app on a Mac whose graphics card has no OpenGL for it, such as one in a virtual machine. This asks the
/// same question first, and then the processor draws.
final bool _graphics = () {
  if (!Platform.isMacOS) return true;
  final gl = DynamicLibrary.open('/System/Library/Frameworks/OpenGL.framework/OpenGL');
  final choose = gl
      .lookupFunction<
        Int32 Function(Pointer<Int32>, Pointer<Pointer<Void>>, Pointer<Int32>),
        int Function(Pointer<Int32>, Pointer<Pointer<Void>>, Pointer<Int32>)
      >('CGLChoosePixelFormat');
  final release = gl.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
    'CGLReleasePixelFormat',
  );
  // The attributes of OpenGLHelpers.createPixelFormat in media_kit_video.
  const wanted = [99, 0x3200, 73, 5, 8, 64, 58, 76, 96, 101, 0];
  return using((a) {
    final list = a<Int32>(wanted.length), format = a<Pointer<Void>>(), count = a<Int32>();
    for (final (i, w) in wanted.indexed) {
      list[i] = w;
    }
    format.value = nullptr;
    choose(list, format, count);
    if (format.value == nullptr) return false;
    release(format.value);
    return true;
  });
}();
