// Plays a file and goes to the whole screen and back, for a recording of the moving picture on a simulator. See
// .github/workflows/film.yml. It is no part of the app.
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:yfvp/main.dart';
import 'package:yfvp/ui/app.dart';
import 'package:yfvp/youtube/models.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final app = await App.start();
  app.lib.set((s) => s.welcomed = true);
  runApp(Yfvp(app));
  final d = await getApplicationDocumentsDirectory();
  final f = File('${d.path}/demo.mp4');
  while (!f.existsSync()) {
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  await Future<void>.delayed(const Duration(seconds: 1));
  await app.ctl.open(Video(id: 'fdemo', title: 'A moving picture', file: f.path));
  await Future<void>.delayed(const Duration(seconds: 3));

  final size = WidgetsBinding.instance.platformDispatcher.views.first;
  Offset at(double x, double y) {
    final s = size.physicalSize / size.devicePixelRatio;
    return Offset(s.width * x, s.height * y);
  }

  Future<void> swipe(Offset from, Offset by) async {
    final g = GestureBinding.instance;
    g.handlePointerEvent(PointerDownEvent(pointer: 77, position: from));
    var p = from;
    for (var i = 0; i < 18; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      g.handlePointerEvent(PointerMoveEvent(pointer: 77, position: p + by / 18, delta: by / 18));
      p += by / 18;
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    g.handlePointerEvent(PointerUpEvent(pointer: 77, position: p));
  }

  for (var n = 0; n < 2; n++) {
    stdout.writeln('DEMO up');
    await swipe(at(0.5, 0.2), const Offset(0, -110));
    await Future<void>.delayed(const Duration(seconds: 3));
    stdout.writeln('DEMO full ${app.ctl.full} ${size.physicalSize}');
    await swipe(at(0.5, 0.35), const Offset(0, 150));
    await Future<void>.delayed(const Duration(seconds: 3));
    stdout.writeln('DEMO page ${app.ctl.full} ${size.physicalSize}');
  }
  stdout.writeln('DEMO over');
}
