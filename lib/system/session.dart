import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' as svc;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:smtc_windows/smtc_windows.dart' as smtc;

import '../player/engine.dart';

/// What is on, as the system shows it.
class Now {
  const Now({
    this.title = '',
    this.channel = '',
    this.picture,
    this.live = false,
    this.next = false,
    this.previous = false,
    this.length = 0,
    this.at = 0,
    this.speed = 1,
    this.playing = false,
    this.waiting = false,
  });
  final String title;
  final String channel;

  /// On the internet or in a file.
  final Uri? picture;
  final bool live;
  final bool next;
  final bool previous;
  final double length;
  final double at;
  final double speed;
  final bool playing;
  final bool waiting;
}

/// The lock screen, the keys for media, headphones and the desktop's own player buttons. iPhones have theirs in Player.swift.
abstract class Session {
  void Function(Ask what, double to)? onAsk;

  /// The sound of something else, such as a call, is over the video. 1 is as loud as before.
  void Function(double level)? onQuiet;

  void show(Now now);
  void gone();

  /// Something plays now, so whatever else made sound has to stop.
  Future<void> loud() async {}

  /// Somebody pressed play or pause, or another video began. An interruption before that has nothing more to say.
  void decided() {}

  /// Null where the system has nothing of the kind.
  static Future<Session?> start(Directory cache) async {
    try {
      if (Platform.isWindows) return await _Windows.start();
      if (Platform.isIOS) return null;
      final s = _Service();
      await svc.AudioService.init(
        builder: () => s._handler,
        config: const svc.AudioServiceConfig(
          androidNotificationChannelId: 'io.github.qap1.yfvp.playing',
          androidNotificationChannelName: 'yfvp',
          androidNotificationChannelDescription: 'The video that is on',
          androidNotificationIcon: 'drawable/ic_stat_yfvp',
          androidNotificationOngoing: true,
          artDownscaleWidth: 640,
          artDownscaleHeight: 640,
        ),
      );
      if (Platform.isAndroid) await s._listen();
      return s;
    } on Object catch (e) {
      debugPrint('media keys: $e');
      return null;
    }
  }

  /// Puts the picture of a video into a file, because the system can't always fetch it by itself.
  static Future<Uri> keep(Directory cache, String name, Uint8List bytes) async {
    final d = Directory(p.join(cache.path, 'now'));
    if (d.existsSync()) {
      for (final f in d.listSync().whereType<File>()) {
        if (p.basename(f.path) != '$name.jpg') f.deleteSync();
      }
    }
    final f = File(p.join(d.path, '$name.jpg'));
    await f.create(recursive: true);
    await f.writeAsBytes(bytes);
    return f.uri;
  }
}

/// Android, Macs and Linux.
class _Service extends Session {
  late final _handler = _Handler(this);
  AudioSession? _sound;

  /// Something else has the sound since the video played.
  bool _stopped = false;
  Timer? _look;
  int _still = 0;
  String _what = '';

  Future<void> _listen() async {
    final s = _sound = await AudioSession.instance;
    await s.configure(
      const AudioSessionConfiguration(
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.movie,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: false,
      ),
    );
    // Headphones were pulled out.
    s.becomingNoisyEventStream.listen((_) => onAsk?.call(Ask.pause, 0));
    s.interruptionEventStream.listen((e) {
      if (e.type == AudioInterruptionType.duck) return onQuiet?.call(e.begin ? 0.3 : 1);
      if (e.begin) {
        if (_stopped || !_handler.playbackState.value.playing) return;
        onAsk?.call(Ask.pause, 0);
        _stopped = true;
        _still = 0;
        // Android does not say when another app that took the sound for good is done with it.
        _look = Timer.periodic(const Duration(seconds: 2), (_) async {
          final busy = await AndroidAudioManager().isMusicActive().catchError((_) => true);
          _still = busy ? 0 : _still + 1;
          if (_still >= 2) _goOn();
        });
      } else {
        _goOn();
      }
    });
  }

  void _goOn() {
    if (!_stopped) return;
    decided();
    onAsk?.call(Ask.play, 0);
  }

  @override
  void decided() {
    _stopped = false;
    _look?.cancel();
  }

  @override
  Future<void> loud() async {
    await _sound?.setActive(true);
  }

  @override
  void show(Now n) {
    final what = '${n.title}|${n.channel}|${n.picture}|${n.length.round()}|${n.live}';
    if (what != _what) {
      _what = what;
      _handler.mediaItem.add(
        svc.MediaItem(
          id: 'now',
          title: n.title,
          artist: n.channel,
          artUri: n.picture,
          duration: n.live || n.length <= 0 ? null : Duration(milliseconds: (n.length * 1000).round()),
        ),
      );
    }
    _handler.playbackState.add(
      svc.PlaybackState(
        controls: [
          if (n.previous) svc.MediaControl.skipToPrevious,
          if (!n.live) svc.MediaControl.rewind,
          n.playing ? svc.MediaControl.pause : svc.MediaControl.play,
          if (!n.live) svc.MediaControl.fastForward,
          if (n.next) svc.MediaControl.skipToNext,
        ],
        androidCompactActionIndices: n.live
            ? [n.previous ? 1 : 0]
            : [for (var i = 0; i < 3; i++) i + (n.previous ? 1 : 0)],
        systemActions: {if (!n.live) svc.MediaAction.seek},
        processingState: n.waiting ? svc.AudioProcessingState.buffering : svc.AudioProcessingState.ready,
        playing: n.playing,
        updatePosition: Duration(milliseconds: (n.at * 1000).round()),
        speed: n.speed,
      ),
    );
  }

  @override
  void gone() {
    _what = '';
    _handler.playbackState.add(svc.PlaybackState());
    _handler.mediaItem.add(null);
    unawaited(_sound?.setActive(false));
  }
}

class _Handler extends svc.BaseAudioHandler {
  _Handler(this._s);
  final _Service _s;
  void _ask(Ask a, [double to = 0]) => _s.onAsk?.call(a, to);

  @override
  Future<void> play() async => _ask(Ask.play);
  @override
  Future<void> pause() async => _ask(Ask.pause);
  @override
  Future<void> stop() async => _ask(Ask.close);
  @override
  Future<void> skipToNext() async => _ask(Ask.next);
  @override
  Future<void> skipToPrevious() async => _ask(Ask.previous);
  @override
  Future<void> fastForward() async => _ask(Ask.forward);
  @override
  Future<void> rewind() async => _ask(Ask.back);
  @override
  Future<void> seek(Duration position) async => _ask(Ask.seek, position.inMilliseconds / 1000);

  /// One button on a headphone: once is stop and go, twice the next, three times the one before.
  @override
  Future<void> click([svc.MediaButton button = svc.MediaButton.media]) async => _ask(switch (button) {
    svc.MediaButton.media => Ask.toggle,
    svc.MediaButton.next => Ask.next,
    svc.MediaButton.previous => Ask.previous,
  });

  /// yfvp was swiped away from the list of open apps. Whoever does that wants it to end.
  @override
  Future<void> onTaskRemoved() async => _ask(Ask.close);
}

class _Windows extends Session {
  _Windows(this._w) {
    _w.buttonPressStream.listen((b) {
      final a = switch (b) {
        smtc.PressedButton.play => Ask.play,
        smtc.PressedButton.pause => Ask.pause,
        smtc.PressedButton.next => Ask.next,
        smtc.PressedButton.previous => Ask.previous,
        smtc.PressedButton.fastForward => Ask.forward,
        smtc.PressedButton.rewind => Ask.back,
        smtc.PressedButton.stop => Ask.close,
        _ => null,
      };
      if (a != null) onAsk?.call(a, 0);
    });
  }

  static Future<_Windows> start() async {
    await smtc.SMTCWindows.initialize();
    return _Windows(smtc.SMTCWindows(enabled: false));
  }

  final smtc.SMTCWindows _w;
  String _what = '', _can = '';
  bool? _playing;
  Future<void> _last = Future.value();

  /// One after the other, in the order they were asked for.
  void _do(Future<void> Function() f) =>
      _last = _last.then((_) => f()).catchError((Object e) => debugPrint('media keys: $e'));

  @override
  void show(Now n) {
    final what = '${n.title}|${n.channel}|${n.picture}', can = '${n.next}|${n.previous}|${n.live}';
    if (!_w.enabled) _do(_w.enableSmtc);
    if (what != _what) {
      _what = what;
      _do(
        () =>
            _w.updateMetadata(smtc.MusicMetadata(title: n.title, artist: n.channel, thumbnail: n.picture?.toString())),
      );
    }
    if (can != _can) {
      _can = can;
      _do(
        () => _w.updateConfig(
          smtc.SMTCConfig(
            playEnabled: true,
            pauseEnabled: true,
            stopEnabled: true,
            nextEnabled: n.next,
            prevEnabled: n.previous,
            fastForwardEnabled: !n.live,
            rewindEnabled: !n.live,
          ),
        ),
      );
    }
    if (n.playing != _playing) {
      _playing = n.playing;
      _do(() => _w.setPlaybackStatus(n.playing ? smtc.PlaybackStatus.playing : smtc.PlaybackStatus.paused));
    }
    if (n.length > 0 && !n.live)
      _do(
        () => _w.updateTimeline(
          smtc.PlaybackTimeline(
            startTimeMs: 0,
            endTimeMs: (n.length * 1000).round(),
            positionMs: (n.at * 1000).round(),
          ),
        ),
      );
  }

  @override
  void gone() {
    _what = _can = '';
    _playing = null;
    _do(() async {
      await _w.setPlaybackStatus(smtc.PlaybackStatus.stopped);
      await _w.clearMetadata();
      await _w.disableSmtc();
    });
  }
}
