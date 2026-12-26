@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:yfvp/core/failure.dart';
import 'package:yfvp/player/mpv.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/youtube/models.dart';

import 'support/fake.dart';

/// Somebody who can't decide and doesn't wait, with the real mpv. Only YouTube is played here, about as slow as it is. Every video has
/// a length and a sample rate of its own, which tell what mpv really plays.
const _rates = [44100, 48000, 32000, 24000, 22050, 16000];
int _seconds(int n) => 40 + n;
String _id(int n) => 'video00000$n';

final bool _can = Platform.isLinux && Process.runSync('which', ['ffmpeg']).exitCode == 0;

void main() {
  final binding = _Binding();
  final files = <String, Uint8List>{};
  late Directory dir;
  late App app;
  late MpvEngine e;
  late bool net;

  setUpAll(() async {
    if (!_can) return;
    MediaKit.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('yfvp_use');
    await Future.wait([
      for (var n = 0; n < _rates.length; n++)
        () async {
          final v = '${dir.path}/v$n.mp4', a = '${dir.path}/a$n.mp4';
          for (final (to, more) in [
            (
              v,
              [
                '-f',
                'lavfi',
                '-i',
                'testsrc2=s=160x90:r=15:d=${_seconds(n)}',
                '-c:v',
                'libx264',
                '-g',
                '45',
                '-preset',
                'ultrafast',
              ],
            ),
            (
              a,
              ['-f', 'lavfi', '-i', 'sine=440:r=${_rates[n]}:d=${_seconds(n)}', '-ar', '${_rates[n]}', '-c:a', 'aac'],
            ),
          ]) {
            final r = await Process.run('ffmpeg', ['-v', 'error', '-y', ...more, '-movflags', 'dash+global_sidx', to]);
            if (r.exitCode != 0) throw StateError('${r.stderr}');
          }
          files['v$n'] = File(v).readAsBytesSync();
          files['a$n'] = File(a).readAsBytesSync();
        }(),
    ]);
    // The part of media_kit that draws is not here. It gets a picture number, as from a window.
    const c = MethodChannel('com.alexmercerind/media_kit_video');
    binding.fake.setMockMethodCallHandler(c, (m) async {
      if (m.method == 'VideoOutputManager.Create') {
        final h = int.parse((m.arguments as Map)['handle'] as String);
        scheduleMicrotask(
          () => binding.fake.handlePlatformMessage(
            c.name,
            c.codec.encodeMethodCall(
              MethodCall('VideoOutput.Resize', {
                'handle': h,
                'id': 1,
                'rect': {'left': 0, 'top': 0, 'width': 160, 'height': 90},
              }),
            ),
            (_) {},
          ),
        );
      }
      return null;
    });
  });
  tearDownAll(() => _can ? dir.deleteSync(recursive: true) : null);

  setUp(() {
    if (!_can) return;
    net = true;
    final dice = Random(3);
    e = MpvEngine();
    // media_kit waits for a picture of the window before it begins.
    final frames = Timer.periodic(const Duration(milliseconds: 30), (_) => binding.scheduleForcedFrame());
    addTearDown(frames.cancel);
    app = fakeApp(
      fakeWeb((r) async {
        await Future<void>.delayed(Duration(milliseconds: 60 + dice.nextInt(250)));
        if (!net) throw const SocketException('gone');
        final u = r.url;
        if (u.path.endsWith('/player')) {
          final n = int.parse(u.queryParameters['id']!.substring(5));
          final j = player(_id(n), seconds: _seconds(n));
          Map<String, Object?> f(int itag, String mime, String file) => {
            'itag': itag,
            'url': 'https://r.googlevideo.com/$file',
            'mimeType': mime,
            'bitrate': 100000,
            'contentLength': '${files[file]!.length}',
            if (mime.startsWith('video')) ...{'width': 640, 'height': 360},
          };
          j['streamingData'] = {
            'expiresInSeconds': '21540',
            'adaptiveFormats': [
              f(134, 'video/mp4; codecs="avc1.4D401E"', 'v$n'),
              f(140, 'audio/mp4; codecs="mp4a.40.2"', 'a$n'),
            ],
          };
          return j;
        }
        if (u.host.startsWith('r.')) {
          final all = files[u.path.substring(1)]!;
          final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(r.headers['Range']!)!;
          final a = int.parse(m[1]!), b = min(int.parse(m[2]!), all.length - 1);
          return http.Response.bytes(
            all.sublist(a, b + 1),
            206,
            headers: {'content-range': 'bytes $a-$b/${all.length}'},
          );
        }
        return {'a': 1};
      }),
      engine: e,
    );
  });
  tearDown(() async {
    if (!_can) return;
    app.ctl.dispose();
    e.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await app.store.flush();
  });

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  void open(int n) => unawaited(app.ctl.open(Video(id: _id(n), title: 'Video $n', seconds: _seconds(n))));

  /// This video plays, with its own picture and its own sound, and goes on.
  Future<void> plays(int n, {int within = 8}) async {
    final since = Stopwatch()..start();
    var f = <String, String>{};
    double a = 0, b = 0;
    while (since.elapsed.inSeconds < within) {
      f = await e.facts();
      a = double.tryParse(f['audio-pts'] ?? '') ?? 0;
      await wait(400);
      b = double.tryParse((await e.facts())['audio-pts'] ?? '') ?? 0;
      if (b > a && a > 0 && (double.tryParse(f['duration'] ?? '') ?? 0).round() == _seconds(n)) break;
    }
    final now = 'shows ${app.ctl.video?.title}, loading ${app.ctl.loading}, ${app.ctl.failure?.why}, $f';
    expect(app.ctl.video!.id, _id(n), reason: now);
    expect(app.ctl.failure, isNull, reason: now);
    expect(app.ctl.loading, isFalse, reason: now);
    expect((double.tryParse(f['duration'] ?? '') ?? 0).round(), _seconds(n), reason: 'its own picture: $now');
    expect(f['current-tracks/audio/demux-samplerate'], '${_rates[n]}', reason: 'its own sound: $now');
    expect(f['track-list/count'], '2', reason: now);
    expect(b, greaterThan(a), reason: 'it goes on: $now');
    expect(app.ctl.playing, isTrue, reason: now);
  }

  void use(String name, Future<void> Function() body) => test(name, body, skip: _can ? null : 'needs Linux and ffmpeg');

  use('twenty videos, one after another, and the last one plays', () async {
    final dice = Random(1);
    for (var i = 0; i < 20; i++) {
      open(i % 6);
      await wait(20 + dice.nextInt(350));
    }
    open(4);
    await plays(4);
  });

  use('to and fro between two, faster and slower each time', () async {
    for (var gap = 700; gap > 0; gap -= 60) {
      open(1);
      await wait(gap);
      open(2);
      await wait(gap ~/ 2);
    }
    await plays(2);
    expect(app.ctl.tries, 0, reason: 'an error of the video before is not one of this');
  });

  use('a jump while it is loading lands there', () async {
    for (final early in [0, 150, 400, 700, 1000]) {
      open(early ~/ 150 % 5);
      await wait(early);
      app.ctl.seek(25);
      await plays(early ~/ 150 % 5);
      expect(e.at.value, inInclusiveRange(24.5, 34), reason: 'after $early ms');
    }
  });

  use('pause while it is loading: it stays quiet, and play plays', () async {
    for (final early in [0, 200, 500, 800]) {
      open(early ~/ 200);
      await wait(early);
      app.ctl.pause();
      await wait(2500);
      expect(app.ctl.loading, isFalse);
      expect(app.ctl.playing, isFalse, reason: 'after $early ms');
      app.ctl.play();
      await plays(early ~/ 200);
    }
  });

  use('a restless finger: speeds, jumps, pauses', () async {
    open(3);
    await plays(3);
    final dice = Random(7);
    for (var i = 0; i < 60; i++) {
      switch (dice.nextInt(5)) {
        case 0:
          app.ctl.hold(const [2.0, 2.25, 3.0, 4.0][dice.nextInt(4)]);
        case 1:
          app.ctl.release();
        case 2:
          app.ctl.jump(dice.nextBool() ? 5 : -10);
        case 3:
          app.ctl.pause();
        case 4:
          app.ctl.play();
      }
      await wait(dice.nextInt(90));
      if (e.at.value > 30) app.ctl.seek(3);
    }
    app.ctl
      ..release()
      ..seek(5)
      ..play();
    await plays(3);
    expect(app.ctl.now, 1);
  });

  use('closed while it is loading: nothing plays', () async {
    for (final early in [0, 200, 500, 800]) {
      open(1);
      await wait(early);
      app.ctl.close();
      await wait(1800);
      expect((await e.facts())['idle-active'], 'yes', reason: 'after $early ms');
      expect(app.ctl.playing, isFalse);
    }
  });

  use('the internet goes and comes back: it goes on by itself', () async {
    open(5);
    await plays(5);
    net = false;
    open(2);
    for (var i = 0; i < 40 && app.ctl.failure == null; i++) {
      await wait(500);
    }
    expect(app.ctl.failure?.kind, Trouble.offline);
    net = true;
    await plays(2, within: 14);
  });
}

/// The real clock and real pictures, but nobody on the other side of the channels.
class _Binding extends WidgetsFlutterBinding {
  late final fake = TestDefaultBinaryMessenger(super.createBinaryMessenger());
  @override
  BinaryMessenger createBinaryMessenger() => fake;
}
