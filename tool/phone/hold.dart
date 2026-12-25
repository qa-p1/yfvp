import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:yfvp/player/apple.dart';
import 'package:yfvp/player/engine.dart';

/// The player of iPhones without the rest of yfvp, for tool/phone/hold.py. It plays the list of tool/speed/serve.py, changes the speed the
/// way a finger does, and writes ten times a second where it is.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final e = AppleEngine();
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: AspectRatio(aspectRatio: 16 / 9, child: e.view()),
      ),
    ),
  );
  final log = File('${Directory.systemTemp.path}/hold.txt').openSync(mode: FileMode.write);
  var part = 'start';
  String? error;
  e.onError = (s) => error = s;
  // It begins again, so that it lasts as long as the test does.
  e.onEnd = () => unawaited(e.seek(0).then((_) => e.play()));
  Timer.periodic(const Duration(milliseconds: 100), (_) {
    log.writeStringSync(
      '${jsonEncode({'t': DateTime.now().millisecondsSinceEpoch, 'part': part, 'at': e.at.value, 'playing': e.playing.value, 'waiting': e.waiting.value, 'fastest': e.fastest.value, 'error': error})}\n',
    );
  });
  const at = 'http://127.0.0.1:8765';
  Source list({bool files = true}) =>
      Source(url: '$at/all.m3u8', files: files ? () async => (picture: '$at/v.mp4', sound: '$at/a.mp4') : null);
  Future<void> say(String p, int ms) {
    part = p;
    return Future<void>.delayed(Duration(milliseconds: ms));
  }

  Future<void> hold(double to, int ms) async {
    unawaited(e.rate(to));
    await say('$to', ms);
  }

  await e.open(list());
  await say('1.0', 5000);
  await hold(2, 2500);
  await hold(2.25, 6000);
  await hold(3, 5000);
  await hold(1, 3000);
  // A second hold, short ones, and one that is over before anything is ready.
  await e.seek(2);
  await say('again', 1500);
  await hold(2.5, 4000);
  await hold(1, 2000);
  await e.open(list());
  await say('new', 3000);
  await hold(2.25, 200);
  await hold(1, 4000);
  // Jumps while it is still loading: once this ended the whole app.
  for (final wait in const [0, 30, 120, 400]) {
    await e.open(list());
    await Future<void>.delayed(Duration(milliseconds: wait));
    await e.seek(20);
    await e.seek(30);
  }
  await say('jump', 3000);
  // A video without files: it stays at twice, and never loads for ever.
  await e.open(list(files: false));
  await say('new', 3000);
  await hold(3, 5000);
  await hold(1, 2000);
  await say('before', 3000);
  await const MethodChannel('yfvp/player').invokeMethod<void>('cut');
  await say('cut', 10000);
  await e.pause();
  await const MethodChannel('yfvp/player').invokeMethod<void>('cut');
  await say('paused', 7000);
  await e.play();
  await say('sound', 1 << 30);
}
